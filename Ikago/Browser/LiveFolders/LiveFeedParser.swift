import Foundation

/// Reads RSS 2.0, RSS 1.0 and Atom into items. A feed is outside data: the size, the number of items, the depth and every
/// text are bounded, dates are read defensively (`LiveFeedDate`), and a document that isn't a feed (a web page) is nil.
enum LiveFeedParser {
    static let maxBytes = 2_000_000
    static let maxEntries = 200
    static let maxDepth = 32
    static let maxText = 2048

    /// The items of `data`, in the feed's order, with links made absolute against `base`. Nil when it isn't a feed. A feed
    /// that breaks off part-way gives the items before the break.
    static func parse(_ data: Data, base: URL) -> [LiveItem]? {
        guard data.count <= maxBytes else { return nil }
        let reader = Reader(base: base)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        _ = parser.parse()
        guard reader.isFeed else { return nil }
        return reader.items
    }

    private final class Reader: NSObject, XMLParserDelegate {
        let base: URL
        var isFeed = false
        var items: [LiveItem] = []
        private var root: String?
        private var path: [String] = []
        private var fields: [String: String] = [:]
        private var text = ""
        /// Depth of the item or entry being read; nil outside one.
        private var itemDepth: Int?
        private var atomLink: String?

        init(base: URL) { self.base = base }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            let name = name.lowercased()
            if root == nil {
                root = name
                isFeed = ["rss", "feed", "rdf:rdf"].contains(name)
                if !isFeed { parser.abortParsing() }
            }
            path.append(name)
            text = ""
            if path.count > LiveFeedParser.maxDepth { parser.abortParsing(); return }
            if itemDepth == nil, name == "item" || name == "entry" {
                itemDepth = path.count
                fields = [:]
                atomLink = nil
            } else if let itemDepth, path.count == itemDepth + 1, name == "link", let href = attributes["href"] {
                // Atom: the alternate link (no rel means alternate); the first one wins.
                let rel = attributes["rel"] ?? "alternate"
                if rel == "alternate", atomLink == nil { atomLink = String(href.prefix(LiveFeedParser.maxText)) }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard itemDepth != nil, text.count < LiveFeedParser.maxText else { return }
            text += string.prefix(LiveFeedParser.maxText - text.count)
        }

        func parser(_ parser: XMLParser, foundCDATA data: Data) {
            self.parser(parser, foundCharacters: String(decoding: data.prefix(LiveFeedParser.maxText), as: UTF8.self))
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            defer { if !path.isEmpty { path.removeLast() } }
            guard let itemDepth else { return }
            let name = name.lowercased()
            if path.count == itemDepth + 1, fields[name] == nil {
                let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { fields[name] = value }
            } else if path.count == itemDepth {
                finishItem()
                self.itemDepth = nil
                if items.count >= LiveFeedParser.maxEntries { parser.abortParsing() }
            }
        }

        private func finishItem() {
            let link = atomLink ?? fields["link"]
            guard let url = link.flatMap({ URL(string: $0, relativeTo: base)?.absoluteURL })?.absoluteString,
                  AddressResolver.isWebURL(url) else { return }
            let id = String((fields["guid"] ?? fields["id"] ?? url).prefix(LiveSource.maxLength))
            let date = ["pubdate", "published", "updated", "dc:date"].lazy.compactMap { self.fields[$0] }.compactMap(LiveFeedDate.parse).first
            let title = (fields["title"] ?? url).split(whereSeparator: \.isNewline).joined(separator: " ")
            items.append(LiveItem(id: id, title: String(title.prefix(LiveItem.maxTitle)), url: url, date: date))
        }
    }
}
