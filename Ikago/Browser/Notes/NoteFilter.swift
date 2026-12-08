import Foundation

/// What the Notes page shows: notes of one Space (or of every Space), matching the search, the site and the tag.
struct NoteFilter: Equatable {
    /// Only this Space's notes, and the notes that belong to every Space; nil shows every note.
    var space: UUID?
    var site: String?
    var tag: String?
    var query = ""

    func apply(to notes: [Note]) -> [Note] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return notes.filter { note in
            if let space, let owner = note.space, owner != space.uuidString { return false }
            if let site, note.site != site { return false }
            if let tag, !note.tags.contains(tag) { return false }
            let haystack = [note.text, note.title ?? "", note.url ?? ""].joined(separator: "\n").lowercased()
            return words.allSatisfy { word in
                haystack.contains(word) || (word.hasPrefix("#") && note.tags.contains(String(word.dropFirst())))
            }
        }
        .sorted { $0.modified != $1.modified ? $0.modified > $1.modified : $0.id < $1.id }
    }

    /// The sites that notes written on a web page belong to, and the tags in the notes, most used first.
    static func sites(in notes: [Note]) -> [String] { Array(Set(notes.compactMap(\.site))).sorted() }

    static func tags(in notes: [Note]) -> [String] {
        let counts = notes.flatMap(\.tags).reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }
}
