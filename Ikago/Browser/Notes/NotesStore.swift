import Foundation
import Observation

/// Every note of one browser profile, shared by the Notes page, the sticky notes over pages and the quick note. Sealed on
/// disk (`Notes.sealed`), saved a moment after the last change. A private window has a store of its own that never
/// reaches the disk and is gone when the window closes.
@MainActor @Observable
final class NotesStore {
    private static var stores: [String: NotesStore] = [:]
    private(set) var notes: [Note] = []
    private(set) var loaded = false
    private(set) var error: String?
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    /// A store kept in `file` (nil: kept in memory only).
    init(file: URL?) {
        self.file = file
        load()
    }

    static func store(for state: BrowserState) -> NotesStore {
        let key = state.isPrivate ? state.privateProfileID : "regular"
        if let store = stores[key] { return store }
        let store = NotesStore(file: state.isPrivate ? nil : defaultFile)
        stores[key] = store
        return store
    }

    static func flush() {
        for store in stores.values where store.file != nil && store.loaded { store.saveTask?.cancel(); store.persist() }
    }

    static func closePrivate(_ profile: String) {
        stores[profile]?.saveTask?.cancel()
        stores.removeValue(forKey: profile)
    }

#if DEBUG
    static func isOpen(_ profile: String) -> Bool { stores[profile] != nil }
#endif

    static var defaultFile: URL {
        if WebProfiles.isTestMode { return SessionStore.testDirectory.appending(path: "Notes.sealed") }
        if let container = ProtectedStorage.container { return container.appending(path: "Ikago/Notes.sealed") }
        return AppIdentity.supportDirectory(home: FileManager.default.homeDirectoryForCurrentUser).appending(path: "Notes.sealed")
    }

    func note(_ id: String) -> Note? { notes.first { $0.id == id } }

    /// The notes stuck on the page at `address`, oldest first (so one never jumps in front of another as notes are added).
    func stickies(on address: String) -> [Note] {
        notes.filter { $0.isStuck(to: address) }.sorted { $0.created < $1.created }
    }

    @discardableResult
    func add(_ note: Note) -> Note {
        var note = note
        let now = Date.now.timeIntervalSince1970
        note.created = now
        note.modified = now
        notes.insert(note, at: 0)
        changed()
        return note
    }

    /// Changes a note. Its text and look count as an edit (`modified`); moving a sticky note doesn't.
    func update(_ id: String, edit: Bool = true, _ change: (inout Note) -> Void) {
        guard loaded, error == nil, let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let before = notes[index]
        change(&notes[index])
        guard notes[index] != before else { return }
        if edit { notes[index].modified = Date.now.timeIntervalSince1970 }
        changed()
    }

    func remove(_ id: String) {
        guard loaded, error == nil else { return }
        notes.removeAll { $0.id == id }
        changed()
    }

    func retry() {
        if loaded { persist() }
        else { error = nil; load() }
    }

    private func changed() {
        guard file != nil else { return }
        dirty = true
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            persist()
        }
    }

    private func load() {
        guard let file else { loaded = true; return }
        do {
            if FileManager.default.fileExists(atPath: file.path) {
                notes = try NoteFile.decode(try SealedStorage.open(try Data(contentsOf: file)))
            }
            loaded = true
        } catch { self.error = "Couldn’t open notes: \(error.localizedDescription)" }
    }

    private func persist() {
        guard let file, dirty else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try SealedStorage.seal(NoteFile.encode(notes)).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            dirty = false
            error = nil
        } catch { self.error = "Couldn’t save notes: \(error.localizedDescription)" }
    }

    /// Writes any change now, for a check that reads the file.
    func saveNow() { saveTask?.cancel(); persist() }
}
