import Foundation

/// Finds a site's feed in its page: `<link rel="alternate" type="application/rss+xml" href="…">` (or atom+xml).
enum LiveFeedDiscovery {
    /// Only the start of a page is read: the links are in its head.
    static let maxBytes = 262_144
    static let maxLinks = 64
    private static let types: Set<String> = ["application/rss+xml", "application/atom+xml"]

    /// The first feed the page at `page` points to, as an absolute web address.
    static func feedURL(inHTML data: Data, page: URL) -> URL? {
        let html = String(decoding: data.prefix(maxBytes), as: UTF8.self)
        var rest = html[...]
        var seen = 0
        while seen < maxLinks, let start = rest.range(of: "<link", options: .caseInsensitive) {
            seen += 1
            let afterName = start.upperBound
            guard let end = rest[afterName...].firstIndex(of: ">") else { return nil }
            rest = rest[end...].dropFirst()
            // "<linkage" is not a link tag.
            guard let first = html[afterName...].first, first.isWhitespace || first == "/" else { continue }
            let attributes = attributes(of: html[afterName..<end])
            guard attributes["rel"]?.lowercased().split(separator: " ").contains("alternate") == true,
                  let type = attributes["type"]?.lowercased(), types.contains(type), let href = attributes["href"] else { continue }
            let address = href.replacingOccurrences(of: "&amp;", with: "&")
            if let url = URL(string: address, relativeTo: page)?.absoluteURL, AddressResolver.isWebURL(url.absoluteString) { return url }
        }
        return nil
    }

    /// `name="value"`, `name='value'` and `name=value` pairs, names in lower case.
    private static func attributes(of tag: Substring) -> [String: String] {
        var result: [String: String] = [:]
        var index = tag.startIndex
        while index < tag.endIndex, result.count < 16 {
            while index < tag.endIndex, tag[index].isWhitespace || tag[index] == "/" { index = tag.index(after: index) }
            let nameStart = index
            while index < tag.endIndex, !tag[index].isWhitespace, tag[index] != "=", tag[index] != "/" { index = tag.index(after: index) }
            let name = tag[nameStart..<index].lowercased()
            while index < tag.endIndex, tag[index].isWhitespace { index = tag.index(after: index) }
            guard index < tag.endIndex, tag[index] == "=" else { continue }
            index = tag.index(after: index)
            while index < tag.endIndex, tag[index].isWhitespace { index = tag.index(after: index) }
            guard index < tag.endIndex else { break }
            let quote = tag[index]
            var value: Substring
            if quote == "\"" || quote == "'" {
                let start = tag.index(after: index)
                let close = tag[start...].firstIndex(of: quote) ?? tag.endIndex
                value = tag[start..<close]
                index = close < tag.endIndex ? tag.index(after: close) : close
            } else {
                let start = index
                while index < tag.endIndex, !tag[index].isWhitespace { index = tag.index(after: index) }
                value = tag[start..<index]
            }
            if !name.isEmpty, result[name] == nil { result[name] = String(value.prefix(LiveFeedParser.maxText)) }
        }
        return result
    }
}
