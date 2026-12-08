import Foundation

/// Why a live folder could not be refreshed, in words for the folder's tooltip.
struct LiveFolderError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// What a refresh brought: the items, newest first, and the address the feed turned out to be at.
struct LiveFetch: Sendable {
    var items: [LiveItem]
    var feedAddress: String?
}

/// Ikago's own requests for live folders: an ephemeral session (no cookies, credentials or cache), bodies cut off at
/// `LiveFeedParser.maxBytes`, a redirect never carries the token to another host or leaves the web, and plain HTTP only
/// where HTTPS-only mode allows it (`blocksHTTP`).
enum LiveFolderFetcher {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.httpAdditionalHeaders = ["User-Agent": HomePhotoNetwork.userAgent]
        return URLSession(configuration: configuration)
    }()

    static func fetch(_ source: LiveSource, token: String?, blocksHTTP: @Sendable (URL) -> Bool) async throws -> LiveFetch {
        let items: [LiveItem]
        var feedAddress: String?
        if source.kind.isGitHub {
            guard let request = GitHubSearch.request(for: source.kind, user: source.target, token: token) else {
                throw LiveFolderError(message: "That isn’t a GitHub user name.")
            }
            let (data, status) = try await load(request, blocksHTTP: blocksHTTP)
            guard status == 200 else { throw LiveFolderError(message: GitHubSearch.message(forStatus: status)) }
            guard let found = GitHubSearch.parse(data) else { throw LiveFolderError(message: "GitHub’s answer wasn’t readable.") }
            items = found
        } else {
            guard let url = URL(string: source.target), AddressResolver.isWebURL(source.target) else {
                throw LiveFolderError(message: "That isn’t a web address.")
            }
            var (found, address) = try await loadFeed(url, blocksHTTP: blocksHTTP)
            if found == nil, let discovered = address {
                // A site's address: its page names the feed.
                (found, address) = try await loadFeed(discovered, blocksHTTP: blocksHTTP)
            }
            guard let found else { throw LiveFolderError(message: "No feed was found at that address.") }
            items = found
            feedAddress = address?.absoluteString
        }
        return LiveFetch(items: sorted(items), feedAddress: feedAddress)
    }

    /// The feed at `url`, or, for a page, the address of the feed it names (and no items). Nil items and no address: neither.
    private static func loadFeed(_ url: URL, blocksHTTP: @Sendable (URL) -> Bool) async throws -> (items: [LiveItem]?, address: URL?) {
        var request = URLRequest(url: url)
        request.setValue("application/rss+xml, application/atom+xml, application/xml;q=0.9, text/html;q=0.8", forHTTPHeaderField: "Accept")
        let (data, status) = try await load(request, blocksHTTP: blocksHTTP)
        guard status == 200 else { throw LiveFolderError(message: "The site answered \(status).") }
        if let items = LiveFeedParser.parse(data, base: url) { return (items, url) }
        return (nil, LiveFeedDiscovery.feedURL(inHTML: data, page: url))
    }

    /// Newest first when the entries are dated (undated ones after them, in the order they came), duplicates dropped, at
    /// most `LiveSource.maxItems`.
    static func sorted(_ items: [LiveItem]) -> [LiveItem] {
        var seen = Set<String>()
        let unique = items.filter { seen.insert($0.id).inserted }
        let ordered = unique.enumerated().sorted { first, second in
            switch (first.element.date, second.element.date) {
            case let (a?, b?) where a != b: a > b
            case (.some, nil): true
            case (nil, .some): false
            default: first.offset < second.offset
            }
        }
        return ordered.prefix(LiveSource.maxItems).map(\.element)
    }

    private static func load(_ request: URLRequest, blocksHTTP: @Sendable (URL) -> Bool) async throws -> (Data, Int) {
        guard let url = request.url, ["http", "https"].contains(url.scheme?.lowercased()), !blocksHTTP(url) else {
            throw LiveFolderError(message: "Only secure addresses are allowed (HTTPS-only mode).")
        }
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: RedirectGuard())
            guard let response = response as? HTTPURLResponse else { throw LiveFolderError(message: "No answer.") }
            var data = Data()
            for try await byte in bytes {
                guard data.count < LiveFeedParser.maxBytes else { throw LiveFolderError(message: "The answer was too large.") }
                data.append(byte)
            }
            return (data, response.statusCode)
        } catch let error as LiveFolderError {
            throw error
        } catch {
            throw LiveFolderError(message: (error as? URLError)?.code == .notConnectedToInternet ? "You are offline." : "The request failed.")
        }
    }

    /// Redirects stay on the web, and take the token to no other host.
    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            guard let next = request.url, ["http", "https"].contains(next.scheme?.lowercased()) else { return nil }
            var request = request
            if next.host?.lowercased() != task.originalRequest?.url?.host?.lowercased() { request.setValue(nil, forHTTPHeaderField: "Authorization") }
            return request
        }
    }
}
