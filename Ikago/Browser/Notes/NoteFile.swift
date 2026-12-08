import Foundation

/// The notes file's contents, before it is sealed. Notes used to be one block of text; that file is read as one note
/// (`legacyID`) and stays as it is until something changes, when it is saved in this format.
enum NoteFile {
    static let legacyID = "scratchpad"
    private static let version = 2

    private struct Payload: Codable {
        var version: Int
        var notes: [Note]
    }

    /// How every file of this format begins (its keys are written sorted, so `notes` comes first).
    private static let opening = Data(#"{"notes":"#.utf8)

    static func encode(_ notes: [Note]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(Payload(version: version, notes: notes))
    }

    /// The notes in `data`: this format, or the old plain text. A damaged file of this format is refused, never read as the
    /// old text (that would show its JSON as a note, and the next save would replace the notes with it). Numbers a note
    /// holds are checked on the way in.
    static func decode(_ data: Data) throws -> [Note] {
        if data.starts(with: opening) {
            let payload = try JSONDecoder().decode(Payload.self, from: data)
            var seen = Set<String>()
            return payload.notes.filter { seen.insert($0.id).inserted }.map { note in
                var note = note
                note.sticky = note.sticky?.checked
                note.created = note.created.isFinite ? note.created : 0
                note.modified = note.modified.isFinite ? note.modified : 0
                return note
            }
        }
        guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        return text.isEmpty ? [] : [Note(id: legacyID, text: text)]
    }
}
