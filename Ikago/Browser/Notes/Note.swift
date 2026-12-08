import Foundation

/// One note. Every kind of note is this: a line jotted from the quick note, a card on the Notes page, a post-it stuck on a
/// site (`sticky`). Saved in `Notes.sealed` (`NoteFile`); every field after `text` is optional, so notes saved earlier load.
struct Note: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var text: String = ""
    /// Seconds since 1970; 0 when the note came from the old single scratchpad and has no known date.
    var created: Double = 0
    var modified: Double = 0
    /// A `NoteColor` name; nil is the default.
    var color: String? = nil
    /// The Space it was written in (`SpaceProfile.id`); nil belongs to every Space.
    var space: String? = nil
    /// The page it was written on, and its title.
    var url: String? = nil
    var title: String? = nil
    /// Present when the note is stuck over the site's pages.
    var sticky: StickyPlacement? = nil

    var noteColor: NoteColor { color.flatMap(NoteColor.init(rawValue:)) ?? .yellow }
}

/// Where and how a sticky note sits over a site.
struct StickyPlacement: Codable, Equatable {
    /// Every page of the site (its origin), or only the exact page.
    var wholeSite = true
    /// Where its top left corner is, as a fraction of the room the page area leaves it (0 left or top, 1 right or bottom),
    /// so it keeps its place when the window or the sidebar changes size.
    var x = 0.78
    var y = 0.1
    /// Shrunk to a small tab at the page's edge.
    var collapsed = false

    /// The saved numbers, checked: a file with a stranger's idea of a fraction never puts a note off the page.
    var checked: StickyPlacement {
        var placement = self
        placement.x = Self.fraction(x)
        placement.y = Self.fraction(y)
        return placement
    }

    init(wholeSite: Bool = true, x: Double = 0.78, y: Double = 0.1, collapsed: Bool = false) {
        self.wholeSite = wholeSite
        self.x = x
        self.y = y
        self.collapsed = collapsed
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        wholeSite = try values.decodeIfPresent(Bool.self, forKey: .wholeSite) ?? true
        x = try values.decodeIfPresent(Double.self, forKey: .x) ?? 0.78
        y = try values.decodeIfPresent(Double.self, forKey: .y) ?? 0.1
        collapsed = try values.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
    }

    static func fraction(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0.5 }
}

extension Note {
    /// Every field may be missing, so a note from a file with fewer (or more) fields still loads.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        text = try values.decodeIfPresent(String.self, forKey: .text) ?? ""
        created = try values.decodeIfPresent(Double.self, forKey: .created) ?? 0
        modified = try values.decodeIfPresent(Double.self, forKey: .modified) ?? 0
        color = try values.decodeIfPresent(String.self, forKey: .color)
        space = try values.decodeIfPresent(String.self, forKey: .space)
        url = try values.decodeIfPresent(String.self, forKey: .url)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        sticky = try values.decodeIfPresent(StickyPlacement.self, forKey: .sticky)
    }

    /// The site a page belongs to (`https://example.com`, with a port when it has one); nil for anything but a web page.
    static func origin(of url: String) -> String? {
        guard AddressResolver.isWebURL(url), let parts = URLComponents(string: url), let scheme = parts.scheme?.lowercased(),
              let host = parts.host?.lowercased(), !host.isEmpty else { return nil }
        return scheme + "://" + host + (parts.port.map { ":\($0)" } ?? "")
    }

    /// The exact page: its address without the part after `#`.
    static func page(of url: String) -> String? {
        guard origin(of: url) != nil, var parts = URLComponents(string: url) else { return nil }
        parts.fragment = nil
        return parts.string
    }

    /// The site this note was written on.
    var site: String? { url.flatMap(Note.origin(of:)) }

    /// Whether the note is stuck on the page at `address`.
    func isStuck(to address: String) -> Bool {
        guard let sticky, let url else { return false }
        return sticky.wholeSite ? Note.origin(of: url) == Note.origin(of: address) && Note.origin(of: address) != nil
            : Note.page(of: url) == Note.page(of: address) && Note.page(of: address) != nil
    }

    /// The `#tags` in the text, lowercased, once each, in order.
    var tags: [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: \.isWhitespace).compactMap { word -> String? in
            guard word.first == "#" else { return nil }
            let tag = word.dropFirst().prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }.lowercased()
            return tag.isEmpty || !seen.insert(tag).inserted ? nil : tag
        }
    }

    /// The note's first line, for a tooltip or a name.
    var headline: String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.isEmpty ? "Empty note" : String(line.prefix(80))
    }
}
