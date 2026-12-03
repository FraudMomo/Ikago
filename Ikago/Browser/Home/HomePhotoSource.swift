import Foundation

/// One photo Ikago may show on Ikago Home, as the Commons API described it, after every field was checked.
struct HomePhotoCandidate: Codable, Equatable, Sendable {
    /// The file's name on Commons, without "File:".
    var title: String
    /// The thumbnail the API returned, never one built here.
    var imageURL: String
    /// The file's page on Commons: where the credit links.
    var pageURL: String
    /// The photographer, as plain text.
    var artist: String
    var license: String?
    var licenseURL: String?
}

/// Where Ikago Home's photo comes from and which addresses it may fetch. Only these origins are ever contacted;
/// every address in a response is checked against them. Scaled thumbnails are served from `thumb.wikimedia.org`, and a
/// photo narrower than the width asked for comes unscaled from `upload.wikimedia.org`.
struct HomePhotoEndpoints: Sendable {
    struct Origin: Hashable, Sendable {
        let host: String
        let port: Int?
    }

    let api: URL
    let imageOrigins: Set<Origin>
    let scheme: String

    static let live = HomePhotoEndpoints(api: URL(string: "https://commons.wikimedia.org/w/api.php")!,
                                         imageOrigins: [Origin(host: "thumb.wikimedia.org", port: nil), Origin(host: "upload.wikimedia.org", port: nil)],
                                         scheme: "https")

    /// The live endpoints; in a debug build `IKAGO_HOME_PHOTO_BASE` points both the API and the images at a local fixture server.
    static var current: HomePhotoEndpoints {
        #if DEBUG
        if let text = DebugEnvironment.value("IKAGO_HOME_PHOTO_BASE"), let base = URL(string: text), base.host != nil { return fixture(base: base) }
        #endif
        return .live
    }

    #if DEBUG
    /// A local server: `<base>/api` answers like the Commons API, and its own address is the only image origin.
    static func fixture(base: URL) -> HomePhotoEndpoints {
        HomePhotoEndpoints(api: base.appending(path: "api"), imageOrigins: [origin(of: base)], scheme: base.scheme ?? "http")
    }
    #endif

    func allowsAPI(_ url: URL) -> Bool { Self.origin(of: url) == Self.origin(of: api) && url.scheme == scheme && url.user == nil }
    func allowsImage(_ url: URL) -> Bool { imageOrigins.contains(Self.origin(of: url)) && url.scheme == scheme && url.user == nil }

    /// Host and port, lowercased, with a scheme's own port left out.
    private static func origin(of url: URL) -> Origin {
        let port = url.port == (url.scheme == "https" ? 443 : 80) ? nil : url.port
        return Origin(host: url.host?.lowercased() ?? "", port: port)
    }
}

/// The Commons API for Ikago Home's photo: the request, and reading the answer. The answer is outside data: every
/// number is range-checked before it becomes an integer, every address is checked, every text is cleaned.
enum HomePhotoSource {
    /// The category Ikago Home's photos come from.
    static let category = "Category:Featured pictures of landscapes"
    /// Candidate limits. Width is the original's: a smaller photo would be stretched.
    static let minimumWidth = 1920
    static let ratios = 1.3...2.4
    /// Photos the API serves unscaled (the original is narrower than the thumbnail asked for) are skipped past this.
    static let maximumUnscaledBytes = 12_000_000
    /// The most a downloaded photo may be.
    static let maximumDownloadBytes = 24_000_000

    struct Batch: Equatable, Sendable {
        var candidates: [HomePhotoCandidate]
        /// What to send back for the next batch, nil at the end of the category.
        var continuation: [String: String]?
        /// How many files the batch held, usable or not.
        var examined: Int
    }

    enum Failure: Error, Equatable, Sendable {
        /// The servers are lagging: back off (the API's `maxlag` error).
        case lagged
        case malformed
    }

    // MARK: Request

    /// Wikimedia only serves thumbnails at standard widths, and rounds a request up to one. 1920 covers every screen up
    /// to that many pixels, 3840 the rest.
    static func thumbnailWidth(screenPixels: Double) -> Int {
        screenPixels.isFinite && screenPixels > 1920 ? 3840 : 1920
    }

    /// One batch of 50 files with what the credit needs. A first request starts at `startPrefix` in the category's sort
    /// order, so different people don't all begin with the same photos; the next ones send `continuation` back as the API gave it.
    static func requestURL(_ endpoints: HomePhotoEndpoints, width: Int, startPrefix: String? = nil, continuation: [String: String]? = nil) -> URL? {
        var items: [(String, String)] = [
            ("action", "query"), ("format", "json"), ("formatversion", "2"), ("maxlag", "5"),
            ("generator", "categorymembers"), ("gcmtitle", category), ("gcmtype", "file"), ("gcmlimit", "50"),
            ("prop", "imageinfo"), ("iiprop", "url|size|mime|extmetadata"), ("iiurlwidth", String(width)),
            ("iiextmetadatafilter", "Artist|LicenseShortName|LicenseUrl|ObjectName|AttributionRequired"),
        ]
        if let continuation, !continuation.isEmpty {
            items += continuation.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        } else if let startPrefix, !startPrefix.isEmpty {
            items.append(("gcmstartsortkeyprefix", startPrefix))
        }
        guard var parts = URLComponents(url: endpoints.api, resolvingAgainstBaseURL: false) else { return nil }
        // Only unreserved characters stay as they are: a continuation token holds `|` and may hold `+`, which the
        // standard query encoding leaves in and a server then reads as a space.
        parts.percentEncodedQuery = items.map { "\(escape($0.0))=\(escape($0.1))" }.joined(separator: "&")
        return parts.url
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    private static func escape(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "" }

    // MARK: Response

    /// The usable candidates of a response, and where the next batch starts.
    static func parse(_ data: Data, endpoints: HomePhotoEndpoints) -> Result<Batch, Failure> {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .failure(.malformed) }
        if let error = root["error"] as? [String: Any] {
            return .failure(error["code"] as? String == "maxlag" ? .lagged : .malformed)
        }
        let pages = (root["query"] as? [String: Any])?["pages"] as? [[String: Any]] ?? []
        var seen = Set<String>()
        var candidates: [HomePhotoCandidate] = []
        for page in pages.prefix(500) {
            guard let candidate = candidate(from: page, endpoints: endpoints), seen.insert(candidate.title).inserted else { continue }
            candidates.append(candidate)
        }
        return .success(Batch(candidates: candidates, continuation: continuation(from: root["continue"]), examined: min(pages.count, 500)))
    }

    private static func candidate(from page: [String: Any], endpoints: HomePhotoEndpoints) -> HomePhotoCandidate? {
        guard let name = page["title"] as? String, name.hasPrefix("File:"), name.utf8.count <= 300,
              let info = (page["imageinfo"] as? [[String: Any]])?.first,
              let mime = (info["mime"] as? String)?.lowercased(), mime == "image/jpeg" || mime == "image/png",
              let width = integer(info["width"], in: 1...1_000_000), let height = integer(info["height"], in: 1...1_000_000),
              width >= minimumWidth, ratios.contains(Double(width) / Double(height)),
              let thumb = (info["thumburl"] as? String).flatMap(URL.init(string:)), endpoints.allowsImage(thumb),
              let thumbWidth = integer(info["thumbwidth"], in: 1...20_000), thumbWidth >= 1280,
              let pageURL = (info["descriptionurl"] as? String).flatMap(URL.init(string:)), isCommonsPage(pageURL)
        else { return nil }
        // An unscaled original has the file's own size; a scaled thumbnail's isn't known until it is downloaded.
        let unscaled = info["url"] as? String == info["thumburl"] as? String || thumbWidth >= width
        if unscaled {
            guard let size = integer(info["size"], in: 0...Int(Int32.max)), size <= maximumUnscaledBytes else { return nil }
        }
        let metadata = info["extmetadata"] as? [String: Any] ?? [:]
        // An artist field that is a whole table (a credit template) is not a name.
        let artistHTML = metadataValue(metadata, "Artist")
        let artist = artistHTML.range(of: "<table", options: .caseInsensitive) == nil ? plainText(fromHTML: artistHTML, limit: 80) : ""
        guard !artist.isEmpty else { return nil }
        let license = plainText(fromHTML: metadataValue(metadata, "LicenseShortName"), limit: 40)
        let licenseURL = URL(string: plainText(fromHTML: metadataValue(metadata, "LicenseUrl"), limit: 300)).flatMap { isLicensePage($0) ? $0 : nil }
        return HomePhotoCandidate(title: String(name.dropFirst(5)), imageURL: thumb.absoluteString, pageURL: pageURL.absoluteString,
                                  artist: artist, license: license.isEmpty ? nil : license, licenseURL: licenseURL?.absoluteString)
    }

    private static func metadataValue(_ metadata: [String: Any], _ key: String) -> String {
        ((metadata[key] as? [String: Any])?["value"] as? String).map { String($0.prefix(4000)) } ?? ""
    }

    /// The credit's links open in a tab when clicked: the file's page, and the licence text from a few known hosts.
    static func isCommonsPage(_ url: URL) -> Bool {
        url.scheme == "https" && url.host?.lowercased() == "commons.wikimedia.org" && url.user == nil && (url.port ?? 443) == 443
    }

    static func isLicensePage(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, (url.port ?? 443) == 443, let host = url.host?.lowercased() else { return false }
        return ["creativecommons.org", "commons.wikimedia.org", "www.gnu.org"].contains(host)
    }

    /// The `continue` object, echoed back as it came: a few short names with short values.
    private static func continuation(from value: Any?) -> [String: String]? {
        guard let object = value as? [String: Any] else { return nil }
        var result: [String: String] = [:]
        for (key, item) in object where result.count < 6 {
            guard key.utf8.count <= 40, key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
                  let text = item as? String, text.utf8.count <= 600 else { return nil }
            result[key] = text
        }
        return result.isEmpty ? nil : result
    }

    /// A JSON number as an integer, only when it is one within `range`: not a boolean, not fractional, not past it.
    static func integer(_ value: Any?, in range: ClosedRange<Int>) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        guard double.isFinite, double == double.rounded(), double >= Double(range.lowerBound), double <= Double(range.upperBound) else { return nil }
        return Int(double)
    }

    // MARK: Text

    /// An HTML snippet as plain text, at most `limit` characters: tags dropped, the common entities decoded, white space
    /// collapsed. Written out here because the system's HTML import starts WebKit.
    static func plainText(fromHTML html: String, limit: Int) -> String {
        let input = Array(html.unicodeScalars)
        var text = ""
        var index = 0
        while index < input.count {
            let scalar = input[index]
            if scalar == "<", index + 1 < input.count, input[index + 1] == "/" || input[index + 1] == "!" || input[index + 1].properties.isAlphabetic {
                if input[index...].starts(with: "<!--".unicodeScalars) {
                    guard let close = (index + 4..<max(index + 4, input.count - 2)).first(where: { input[$0...].starts(with: "-->".unicodeScalars) }) else { break }
                    index = close + 3
                    continue
                }
                guard let end = input[index...].firstIndex(of: ">") else { break }
                let name = input[(index + 1)..<end].drop { $0 == "/" }.prefix { $0.properties.isAlphabetic }
                if ["br", "p", "div", "li"].contains(String(String.UnicodeScalarView(name)).lowercased()) { text += " " }
                index = end + 1
            } else if scalar == "&", let (decoded, length) = entity(in: input[index...]) {
                text.unicodeScalars.append(decoded)
                index += length
            } else {
                text.unicodeScalars.append(scalar)
                index += 1
            }
        }
        var clean = ""
        var gap = false
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .spaceSeparator, .lineSeparator, .paragraphSeparator: gap = true
            case .control: if scalar == "\t" || scalar == "\n" || scalar == "\r" { gap = true }
            // Direction overrides and other invisible marks could make a name read as something else.
            case .format, .surrogate, .privateUse, .unassigned: break
            default:
                if gap, !clean.isEmpty { clean += " " }
                gap = false
                clean.unicodeScalars.append(scalar)
            }
        }
        return clean.count > limit ? String(clean.prefix(max(0, limit - 1))) + "…" : clean
    }

    /// The entity at the start of `text` and how many scalars it takes: a handful of named ones, and numeric ones.
    private static func entity(in text: ArraySlice<Unicode.Scalar>) -> (Unicode.Scalar, Int)? {
        let named: [String: Unicode.Scalar] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
                                               "copy": "©", "ndash": "–", "mdash": "—", "hellip": "…", "laquo": "«", "raquo": "»"]
        guard let end = text.prefix(12).firstIndex(of: ";") else { return nil }
        let body = String(String.UnicodeScalarView(text[(text.startIndex + 1)..<end]))
        let length = end - text.startIndex + 1
        if let scalar = named[body] { return (scalar, length) }
        guard body.hasPrefix("#"), body.count > 1 else { return nil }
        let digits = body.dropFirst()
        let value = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits, radix: 10)
        return value.flatMap(Unicode.Scalar.init).map { ($0, length) }
    }
}
