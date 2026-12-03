import Foundation

/// How long to leave Wikimedia alone after a failed request, kept with the photo cache so a relaunch doesn't start over.
/// The wait grows with each failure in a row (5 s, 10 s, 20 s… up to an hour), and a `Retry-After` longer than that wins.
struct HomePhotoBackoff: Codable, Equatable, Sendable {
    var failures = 0
    var notBefore: Date? = nil

    static let first: TimeInterval = 5
    static let ceiling: TimeInterval = 3600
    static let longestRetryAfter: TimeInterval = 86_400

    func allows(at now: Date) -> Bool { notBefore.map { now >= $0 } ?? true }

    mutating func failed(retryAfter: TimeInterval?, at now: Date) {
        failures = min(failures + 1, 64)
        notBefore = now.addingTimeInterval(Self.delay(failures: failures, retryAfter: retryAfter))
    }

    mutating func succeeded() { self = HomePhotoBackoff() }

    static func delay(failures: Int, retryAfter: TimeInterval?) -> TimeInterval {
        let exponent = Double(min(max(failures - 1, 0), 20))
        let own = min(first * pow(2, exponent), ceiling)
        let asked = retryAfter.flatMap { $0.isFinite ? min(max($0, 0), longestRetryAfter) : nil } ?? 0
        return max(own, asked)
    }

    /// A `Retry-After` header: seconds, or a date.
    static func retryAfter(_ header: String?, now: Date = Date()) -> TimeInterval? {
        guard let header = header?.trimmingCharacters(in: .whitespaces), !header.isEmpty, header.utf8.count <= 64 else { return nil }
        if header.utf8.count <= 7, header.allSatisfy(\.isASCII), let seconds = Double(header), seconds.isFinite { return min(max(seconds, 0), longestRetryAfter) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: header).map { min(max($0.timeIntervalSince(now), 0), longestRetryAfter) }
    }
}

enum HomePhotoNetworkError: Error, Sendable {
    /// The answer was not 200. `retryAfter` is what the server asked for.
    case status(Int, retryAfter: TimeInterval?)
    /// The file is gone or the address was refused: no reason to leave Wikimedia alone.
    case unusable
    /// No answer: offline, a timeout, a refused connection.
    case transport
    case tooLarge
}

/// Ikago's requests to Wikimedia: their own session, so nothing is shared with a page or another feature. No cookies, no
/// credentials, no cache; a User-Agent that names the app and where to reach its developers, as Wikimedia asks; never
/// on Low Data Mode; one request at a time; only the addresses `HomePhotoEndpoints` allows, redirects included.
final class HomePhotoNetwork: Sendable {
    static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        return "Ikago/\(version) (https://github.com/FraudMomo/Ikago)"
    }

    private let session: URLSession
    private let allows: @Sendable (URL) -> Bool

    init(endpoints: HomePhotoEndpoints) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.allowsConstrainedNetworkAccess = false
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 180
        configuration.httpAdditionalHeaders = ["User-Agent": Self.userAgent]
        session = URLSession(configuration: configuration)
        allows = { endpoints.allowsAPI($0) || endpoints.allowsImage($0) }
    }

    /// Downloads `url` to a new temporary file of at most `maxBytes`, and answers its headers. A photo asked for ahead of
    /// time (`background`) waits for a connection that isn't a hotspot or cellular one.
    func download(_ url: URL, maxBytes: Int, background: Bool = false, accept: String) async throws -> (file: URL, response: HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        if background {
            request.allowsExpensiveNetworkAccess = false
            request.networkServiceType = .background
        }
        let transfer = TransferGuard(allows: allows, limit: Int64(maxBytes))
        let location: URL, response: URLResponse
        do { (location, response) = try await session.download(for: request, delegate: transfer) } catch {
            if transfer.exceededLimit { throw HomePhotoNetworkError.tooLarge }
            if Task.isCancelled { throw CancellationError() }
            throw HomePhotoNetworkError.transport
        }
        // The system hands the file over here and deletes it with the next request, so it moves to a name of ours now.
        let file = FileManager.default.temporaryDirectory.appending(path: "ikago-home-photo-\(UUID().uuidString)")
        guard let http = response as? HTTPURLResponse, (try? FileManager.default.moveItem(at: location, to: file)) != nil else { throw HomePhotoNetworkError.transport }
        // The delegate cuts a long transfer off as it grows; a short one can be complete before it hears of it.
        if let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > maxBytes {
            try? FileManager.default.removeItem(at: file)
            throw HomePhotoNetworkError.tooLarge
        }
        guard http.statusCode == 200 else {
            try? FileManager.default.removeItem(at: file)
            if http.statusCode == 404 || http.statusCode == 410 { throw HomePhotoNetworkError.unusable }
            throw HomePhotoNetworkError.status(http.statusCode, retryAfter: HomePhotoBackoff.retryAfter(http.value(forHTTPHeaderField: "Retry-After")))
        }
        if let final = http.url, !allows(final) {
            try? FileManager.default.removeItem(at: file)
            throw HomePhotoNetworkError.unusable
        }
        return (file, http)
    }

    /// Keeps a transfer to the allowed addresses and to its size.
    private final class TransferGuard: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        let allows: @Sendable (URL) -> Bool
        private let limit: Int64
        private let lock = NSLock()
        private var exceeded = false

        init(allows: @escaping @Sendable (URL) -> Bool, limit: Int64) {
            self.allows = allows
            self.limit = limit
        }

        var exceededLimit: Bool { lock.withLock { exceeded } }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(request.url.map(allows) == true ? request : nil)
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
            guard totalBytesWritten > limit || totalBytesExpectedToWrite > limit else { return }
            lock.withLock { exceeded = true }
            downloadTask.cancel()
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    }
}
