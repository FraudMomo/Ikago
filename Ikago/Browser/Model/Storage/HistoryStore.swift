import Foundation

/// Browsing history on disk, beside the session and sealed like it: one entry per page (its latest visit), up to
/// `maxVisits`, newest first.
///
/// History grows with every page, so it isn't rewritten whole on each change, as the session is. `history.sealed` holds
/// every entry; `history.journal` holds what changed since, as sealed records appended one after another (a length,
/// then the record). Loading reads both, and folds the journal into the file when it has records, or once it grows
/// past `journalLimit`. A record cut short by a crash ends the journal: what follows it is ignored. Removing entries
/// (Clear Browsing Data, deleting from History) rewrites the file and drops the journal, so nothing removed stays on
/// disk; dropping the oldest entries past the limit doesn't, and the next rewrite leaves them out.
///
/// Every read and write runs in order on one queue. Saves are diffs against what this store last wrote, so the caller
/// must not save until it has merged what `load` returned (`BrowserState.historyReady`): an empty list would read as
/// everything deleted.
final class HistoryStore: @unchecked Sendable {
    static let maxVisits = 100_000
    /// Past this the journal is folded into the file (a few thousand visits).
    static let journalLimit = 2_000_000
    let directory: URL
    private let queue = DispatchQueue(label: "app.ikago.history", qos: .utility)
    // Only touched on `queue`.
    private var saved: [String: Visit] = [:]
    private var journalBytes = 0
    private var loaded = false

    init(directory: URL) { self.directory = directory }
    private var file: URL { directory.appending(path: "history.sealed") }
    private var journal: URL { directory.appending(path: "history.journal") }
    private var pending: URL { directory.appending(path: "history.pending") }

    struct File: Codable { var version = 1; var visits: [Visit] }

    /// Reads history off the main thread and hands it back on the main actor, newest first.
    func load(_ done: @escaping @MainActor @Sendable ([Visit]) -> Void) {
        queue.async {
            let visits = self.read()
            Task { @MainActor in done(visits) }
        }
    }

    /// Writes what changed since the last save, in the background.
    func save(_ visits: [Visit]) {
        let box = VisitsBox(visits)
        queue.async { self.write(box.visits) }
    }

    /// The same, finishing before it returns (quitting).
    func saveAndWait(_ visits: [Visit]) {
        let box = VisitsBox(visits)
        queue.sync { self.write(box.visits) }
    }

    /// Waits for every queued read and write (checks).
    func wait() { queue.sync {} }

    // MARK: Reading

    private func read() -> [Visit] {
        var merged: [String: Visit] = [:]
        if let data = try? Data(contentsOf: file) {
            if let visits = Self.decode(data) {
                for visit in visits where merged[visit.url] == nil { merged[visit.url] = visit }
            } else {
                // Kept aside for recovery, never overwritten; history starts from the journal.
                let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
                try? FileManager.default.moveItem(at: file, to: directory.appending(path: "history.unreadable-\(stamp).sealed"))
            }
        }
        let records = (try? Data(contentsOf: journal)).map(Self.records) ?? []
        for record in records {
            for visit in record { merged[visit.url] = visit }
        }
        let visits = Self.ordered(Array(merged.values))
        saved = Dictionary(visits.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        loaded = true
        journalBytes = 0
        // Fold a journal in now, so it starts empty each launch; also drops what a crash cut short.
        if FileManager.default.fileExists(atPath: journal.path) { rewrite(visits) }
        return visits
    }

    /// The file's entries, or nil when it isn't a history file this version can read. Entries that aren't web pages,
    /// or are too long, are left out, never the whole file.
    static func decode(_ data: Data) -> [Visit]? {
        guard data.count <= 64_000_000, let plain = try? SealedStorage.open(data),
              let file = try? JSONDecoder().decode(File.self, from: plain) else { return nil }
        return usable(file.visits)
    }

    /// The journal's records, up to the first one that is cut short or can't be opened.
    static func records(_ data: Data) -> [[Visit]] {
        var out: [[Visit]] = [], offset = 0
        while data.count - offset >= 4 {
            let length = data[data.startIndex + offset ..< data.startIndex + offset + 4].reduce(0) { $0 << 8 | Int($1) }
            offset += 4
            guard length > 0, length <= 16_000_000, data.count - offset >= length else { break }
            let sealed = data[data.startIndex + offset ..< data.startIndex + offset + length]
            offset += length
            guard let plain = try? SealedStorage.open(Data(sealed)), let visits = try? JSONDecoder().decode([Visit].self, from: plain) else { break }
            out.append(usable(visits))
        }
        return out
    }

    /// Web pages only, within the session's limits, and counts within what `recordVisit` adds to.
    static func usable(_ visits: [Visit]) -> [Visit] {
        visits.compactMap { visit in
            guard visit.url.utf8.count <= 8192, visit.title.utf8.count <= 2048, AddressResolver.isWebURL(visit.url) else { return nil }
            var visit = visit
            visit.visits = visit.visits.map { min(max($0, 1), 1_000_000) }
            visit.typed = visit.typed.map { min(max($0, 0), 1_000_000) }
            return visit
        }
    }

    /// Newest first, at most `maxVisits`.
    static func ordered(_ visits: [Visit]) -> [Visit] {
        Array(visits.sorted { $0.time > $1.time }.prefix(maxVisits))
    }

    // MARK: Writing

    private func write(_ visits: [Visit]) {
        guard loaded else { return }
        var current: [String: Visit] = [:]
        current.reserveCapacity(visits.count)
        for visit in visits where current[visit.url] == nil { current[visit.url] = visit }
        let changed = current.values.filter { saved[$0.url] != $0 }
        let gone = saved.keys.filter { current[$0] == nil }
        // At the limit, the oldest entries fall off as new ones come in: that is not a removal.
        let oldest = visits.map(\.time).min() ?? 0
        let removed = gone.contains { visits.count < Self.maxVisits || (saved[$0]?.time ?? 0) >= oldest }
        if removed {
            rewrite(Self.ordered(Array(current.values)))
            return
        }
        for url in gone { saved[url] = nil }
        guard !changed.isEmpty else { return }
        do {
            let data = Self.frame(try SealedStorage.seal(JSONEncoder().encode(changed)))
            try append(data)
            journalBytes += data.count
            for visit in changed { saved[visit.url] = visit }
            if journalBytes > Self.journalLimit { rewrite(Self.ordered(Array(current.values))) }
        } catch {
            // Not written: the next save rewrites everything rather than lose these.
            NSLog("Ikago: history not saved: \(error)")
            rewrite(Self.ordered(Array(current.values)))
        }
    }

    /// The whole history into the file (written beside it and renamed over it), then the journal removed.
    private func rewrite(_ visits: [Visit]) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let data = try SealedStorage.seal(JSONEncoder().encode(File(visits: visits)))
            try Self.writeSynced(data, to: pending, append: false)
            guard rename(pending.path, file.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
            try? FileManager.default.removeItem(at: journal)
            let dirFD = Darwin.open(directory.path, O_RDONLY)
            if dirFD >= 0 { fsync(dirFD); close(dirFD) }
            saved = Dictionary(visits.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
            journalBytes = 0
        } catch {
            NSLog("Ikago: history not saved: \(error)")
        }
    }

    /// A journal record: its length in four bytes, then the sealed record.
    static func frame(_ record: Data) -> Data {
        var data = Data(count: 4)
        for i in 0..<4 { data[i] = UInt8((record.count >> (8 * (3 - i))) & 0xFF) }
        return data + record
    }

    private func append(_ data: Data) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Self.writeSynced(data, to: journal, append: true)
    }

    private static func writeSynced(_ data: Data, to url: URL, append: Bool) throws {
        let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | (append ? O_APPEND : O_TRUNC), 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let written = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        let synced = fsync(fd) == 0
        close(fd)
        guard written == data.count, synced else { throw CocoaError(.fileWriteUnknown) }
    }

    #if DEBUG
    /// Every entry on disk, the file's and the journal's, read without folding anything (checks).
    static func onDisk(in directory: URL) -> [Visit] {
        let file = (try? Data(contentsOf: directory.appending(path: "history.sealed"))).flatMap(decode) ?? []
        let journal = (try? Data(contentsOf: directory.appending(path: "history.journal"))).map(records) ?? []
        return file + journal.flatMap { $0 }
    }
    #endif

    /// What `load` and the saves merge: the store's entries, then any the caller already has (a session from before
    /// this store, visits made while it loaded), newer ones winning.
    static func merge(_ stored: [Visit], _ current: [Visit]) -> [Visit] {
        guard !current.isEmpty else { return stored }
        var merged = Dictionary(stored.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        for visit in current where (merged[visit.url]?.time ?? 0) <= visit.time { merged[visit.url] = visit }
        return ordered(Array(merged.values))
    }
}

/// Hands a history list to the store's queue.
private struct VisitsBox: @unchecked Sendable {
    let visits: [Visit]
    init(_ visits: [Visit]) { self.visits = visits }
}
