import Foundation

/// View Source (⌥⌘U): a tab at `view-source:` and the page's address. Chromium shows those addresses itself. WebKit has
/// no view of its own, so `ViewSourceSchemeHandler` answers them with `document`: the source as the page received it,
/// numbered and colored, in a document that runs nothing.
///
/// The source comes from the tab it was asked for (`capture`), as that tab received it: a page made by a form post, or
/// one that needs a sign-in, can't be asked for again. Without one (typed, reloaded, reopened) the page is fetched again
/// with its Space's cookies.
enum PageSource {
    static let scheme = "view-source"
    /// Larger sources are shown without colors, and past `maxBytes` cut short.
    static let maxColoredBytes = 2_000_000, maxBytes = 20_000_000

    static func address(for url: String) -> String? {
        AddressResolver.isWebURL(url) ? "\(scheme):\(url)" : nil
    }

    /// The page a `view-source:` address shows; nil unless it is a web page.
    static func page(of address: String) -> URL? {
        guard address.lowercased().hasPrefix(scheme + ":") else { return nil }
        let inner = String(address.dropFirst(scheme.count + 1))
        return AddressResolver.isWebURL(inner) ? URL(string: inner) : nil
    }

    // MARK: Captured sources

    @MainActor private static var captured: [String: (source: String, time: Date)] = [:]

    /// Keeps `source` for the `view-source:` tab about to open for `url`; taken once, within a minute.
    @MainActor static func capture(_ source: String, for url: String) {
        captured = captured.filter { Date().timeIntervalSince($0.value.time) < 60 }
        captured[url] = (source, Date())
    }

    @MainActor static func take(_ url: String) -> String? {
        guard let entry = captured.removeValue(forKey: url), Date().timeIntervalSince(entry.time) < 60 else { return nil }
        return entry.source
    }

    /// Text from bytes in the encoding the page named, else UTF-8, else Latin-1 (which reads any bytes).
    static func text(_ data: Data, encoding name: String?) -> String {
        let data = data.prefix(maxBytes)
        if let name, case let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString), cf != kCFStringEncodingInvalidId,
           let text = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))) {
            return text
        }
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    // MARK: The document

    /// The source as a page: numbered lines, tags, attributes, strings and comments in color, long lines wrapped.
    /// Its policy allows only its own styles, so nothing in the source can run or load.
    static func document(_ source: String, url: String) -> String {
        let source = source.utf8.count > maxBytes ? String(decoding: Data(source.utf8).prefix(maxBytes), as: UTF8.self) : source
        let colored = source.utf8.count <= maxColoredBytes
        var body = ""
        body.reserveCapacity(source.utf8.count * 2)
        var line = 1
        body += "<li>"
        for token in colored ? tokens(source) : [(.text, Substring(source))] {
            let pieces = token.text.split(separator: "\n", omittingEmptySubsequences: false)
            for (index, piece) in pieces.enumerated() {
                if index > 0 { body += "</li>\n<li>"; line += 1 }
                guard !piece.isEmpty else { continue }
                if let style = token.kind.style { body += "<span class=\(style)>\(escape(piece))</span>" } else { body += escape(piece) }
            }
        }
        body += "</li>"
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
        <meta name="color-scheme" content="light dark"><title>Source of \(escape(Substring(url)))</title>
        <style>
        body { margin: 0; font: 12px/1.5 ui-monospace, SF Mono, Menlo, monospace; background: Canvas; color: CanvasText; }
        ol { margin: 0; padding: 8px 12px 24px calc(\(String(line).count)ch + 28px); }
        li { white-space: pre-wrap; overflow-wrap: anywhere; padding-left: 12px; border-left: 1px solid rgba(128,128,128,.25); }
        li::marker { content: counter(list-item); color: rgba(128,128,128,.8); font-size: 11px; }
        .t { color: #b5179e } .a { color: #8a5a00 } .s { color: #1a7f37 } .c { color: #6e7781; font-style: italic } .d { color: #6e7781 }
        @media (prefers-color-scheme: dark) { .t { color: #f283d6 } .a { color: #e3b341 } .s { color: #7ee2a8 } .c, .d { color: #8b949e } }
        </style></head><body><ol>\(body)</ol></body></html>
        """
    }

    enum Kind {
        case text, tag, attribute, string, comment, doctype
        var style: String? {
            switch self {
            case .text: nil
            case .tag: "t"
            case .attribute: "a"
            case .string: "s"
            case .comment: "c"
            case .doctype: "d"
            }
        }
    }

    /// HTML split into what is colored: comments, doctypes, tags with their attributes and quoted values, and text.
    /// The contents of `script` and `style` stay text. Anything that doesn't parse is text, never dropped.
    static func tokens(_ source: String) -> [(kind: Kind, text: Substring)] {
        var out: [(Kind, Substring)] = []
        var i = source.startIndex, textStart = i
        func flush(_ end: String.Index) { if textStart < end { out.append((.text, source[textStart..<end])) } }
        var rawUntil: String?  // inside <script> or <style>: everything is text until its closing tag
        while i < source.endIndex {
            if let closing = rawUntil {
                guard let end = source.range(of: closing, options: .caseInsensitive, range: i..<source.endIndex) else { i = source.endIndex; break }
                i = end.lowerBound; rawUntil = nil; continue
            }
            guard source[i] == "<" else { i = source.index(after: i); continue }
            let rest = source[i...]
            if rest.hasPrefix("<!--") {
                flush(i)
                let end = source.range(of: "-->", range: i..<source.endIndex)?.upperBound ?? source.endIndex
                out.append((.comment, source[i..<end])); i = end; textStart = i; continue
            }
            if rest.hasPrefix("<!") || rest.hasPrefix("<?") {
                flush(i)
                let end = source[i...].firstIndex(of: ">").map { source.index(after: $0) } ?? source.endIndex
                out.append((.doctype, source[i..<end])); i = end; textStart = i; continue
            }
            let next = source.index(after: i)
            guard next < source.endIndex, source[next].isLetter || source[next] == "/" else { i = next; continue }
            flush(i)
            // The tag's name, then its attributes and their values, up to ">".
            var j = next
            if source[j] == "/" { j = source.index(after: j) }
            while j < source.endIndex, !source[j].isWhitespace, source[j] != ">", source[j] != "/" { j = source.index(after: j) }
            let name = source[source.index(after: i)..<j].lowercased()
            out.append((.tag, source[i..<j]))
            while j < source.endIndex, source[j] != ">" {
                let start = j
                if source[j] == "\"" || source[j] == "'" {
                    let quote = source[j]
                    j = source.index(after: j)
                    while j < source.endIndex, source[j] != quote { j = source.index(after: j) }
                    if j < source.endIndex { j = source.index(after: j) }
                    out.append((.string, source[start..<j]))
                } else if source[j].isWhitespace || source[j] == "=" || source[j] == "/" {
                    while j < source.endIndex, source[j].isWhitespace || source[j] == "=" || source[j] == "/" { j = source.index(after: j) }
                    out.append((.text, source[start..<j]))
                } else {
                    while j < source.endIndex, !source[j].isWhitespace, !"=>/\"'".contains(source[j]) { j = source.index(after: j) }
                    out.append((.attribute, source[start..<j]))
                }
            }
            if j < source.endIndex { j = source.index(after: j); out.append((.tag, source[source.index(before: j)..<j])) }
            if name == "script" || name == "style" { rawUntil = "</" + name }
            i = j; textStart = i
        }
        flush(source.endIndex)
        return out
    }

    static func escape(_ text: Substring) -> String {
        var out = ""
        out.reserveCapacity(text.utf8.count)
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(character)
            }
        }
        return out
    }
}
