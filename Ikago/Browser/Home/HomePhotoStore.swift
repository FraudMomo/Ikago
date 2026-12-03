import Foundation

/// The photo of the day for Ikago Home, on disk: a short list of candidates from Commons, today's photo, and tomorrow's
/// already downloaded, so the page changes at midnight without waiting and works offline.
///
/// Traffic stays small. A batch of 50 files costs one request and yields about 20 usable photos, which last about three
/// weeks, one a day; a new batch is asked for only when they run out. Each day costs one download, and the next day's is
/// fetched ahead. A failed request leaves Wikimedia alone for a growing time (`HomePhotoBackoff`), and whatever failed,
/// the last good photo stays. Only today's and tomorrow's files are kept.
///
/// Everything here is public data in plain files beside the session, never in it.
@MainActor
final class HomePhotoStore {
    struct Slot: Codable, Equatable {
        var candidate: HomePhotoCandidate
        /// The file's name in the folder.
        var file: String
        /// The day it became the photo of the day (`dayNumber`); nil for one fetched ahead.
        var day: Int?
    }

    struct State: Codable, Equatable {
        /// Photos not shown yet, in the order they will be (shuffled when a batch came in).
        var pending: [HomePhotoCandidate] = []
        /// Where the next batch starts, nil at the category's end.
        var continuation: [String: String]? = nil
        /// A first batch was asked for: it began at a random place, later ones follow on.
        var started = false
        var current: Slot? = nil
        var next: Slot? = nil
        var backoff = HomePhotoBackoff()
    }

    private enum Download {
        case slot(Slot)
        /// This one can't be used (gone, too big, not an image): try another.
        case skip
        case failed
    }

    static let stateFile = "state.json"
    private static let maximumPending = 200
    private static let maximumStateBytes = 2_000_000

    let directory: URL
    private(set) var state: State
    /// Called when today's photo is a different one.
    var onChange: (() -> Void)?
    private let endpoints: HomePhotoEndpoints
    private let network: HomePhotoNetwork
    private let width: Int
    private let now: () -> Date
    private let calendar: Calendar
    private let startPrefix: () -> String
    private var running: Task<Void, Never>?
    private var removal: Task<Void, Never>?

    /// - Parameters:
    ///   - width: the thumbnail width to ask for (`HomePhotoSource.thumbnailWidth`).
    ///   - startPrefix: where in the category's order the very first batch begins.
    init(directory: URL, endpoints: HomePhotoEndpoints, width: Int, now: @escaping () -> Date = Date.init,
         calendar: Calendar = .current, startPrefix: @escaping () -> String = HomePhotoStore.randomLetter) {
        self.directory = directory
        self.endpoints = endpoints
        self.network = HomePhotoNetwork(endpoints: endpoints)
        self.width = width
        self.now = now
        self.calendar = calendar
        self.startPrefix = startPrefix
        state = Self.load(directory) ?? State()
        trim()
    }

    /// A letter from A to W: later ones leave a first batch with only a few files.
    nonisolated static func randomLetter() -> String {
        String(UnicodeScalar(UInt8(65 + Int.random(in: 0..<23))))
    }

    var dayNumber: Int { Self.dayNumber(now(), calendar) }

    static func dayNumber(_ date: Date, _ calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }

    /// The photo's file, when it is on disk.
    func fileURL(_ slot: Slot) -> URL? {
        guard !slot.file.isEmpty, !slot.file.contains("/"), !slot.file.hasPrefix(".") else { return nil }
        let url = directory.appending(path: slot.file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: Refreshing

    /// Makes today's photo the photo of the day and gets tomorrow's ready. Does nothing while another refresh runs.
    func refresh() async {
        await removal?.value
        if let running { await running.value; return }
        let task = Task { await self.update() }
        running = task
        await task.value
        running = nil
    }

    private func update() async {
        let today = dayNumber
        if state.current?.day != today || state.current.flatMap(fileURL) == nil {
            if let next = state.next, fileURL(next) != nil {
                state.current = Slot(candidate: next.candidate, file: next.file, day: today)
                state.next = nil
                save()
                onChange?()
            } else if let slot = await fetchSlot(background: false), !Task.isCancelled {
                state.current = Slot(candidate: slot.candidate, file: slot.file, day: today)
                save()
                onChange?()
            }
        }
        // Tomorrow's photo, only when today's is in place.
        if state.current != nil, state.next == nil, !Task.isCancelled, let slot = await fetchSlot(background: true), !Task.isCancelled {
            state.next = slot
            save()
        }
        if !Task.isCancelled { trim() }
    }

    /// The next candidate, downloaded; nil when the network says to wait or nothing could be fetched.
    private func fetchSlot(background: Bool) async -> Slot? {
        for _ in 0..<3 {
            guard !Task.isCancelled, let candidate = await takeCandidate() else { return nil }
            switch await download(candidate, background: background) {
            case .slot(let slot): return slot
            case .skip: continue
            case .failed: return nil
            }
        }
        return nil
    }

    /// The first pending candidate, asking for another batch (at most three) when none is left.
    private func takeCandidate() async -> HomePhotoCandidate? {
        var batches = 0
        while state.pending.isEmpty, batches < 3 {
            guard state.backoff.allows(at: now()), !Task.isCancelled, await fetchBatch() else { return nil }
            batches += 1
        }
        guard !Task.isCancelled, state.backoff.allows(at: now()), !state.pending.isEmpty else { return nil }
        let candidate = state.pending.removeFirst()
        save()
        return candidate
    }

    private func fetchBatch() async -> Bool {
        let first = state.continuation == nil && !state.started
        guard let url = HomePhotoSource.requestURL(endpoints, width: width, startPrefix: first ? startPrefix() : nil, continuation: state.continuation) else {
            failed(nil)
            return false
        }
        let endpoints = endpoints
        do {
            let (file, response) = try await network.download(url, maxBytes: 4_000_000, accept: "application/json")
            let result = await Task.detached(priority: .utility) {
                defer { try? FileManager.default.removeItem(at: file) }
                return (try? Data(contentsOf: file)).map { HomePhotoSource.parse($0, endpoints: endpoints) } ?? .failure(.malformed)
            }.value
            guard !Task.isCancelled else { return false }
            switch result {
            case .success(let batch):
                state.backoff.succeeded()
                state.started = true
                state.continuation = batch.continuation
                let known = Set(state.pending.map(\.title) + [state.current?.candidate.title, state.next?.candidate.title].compactMap { $0 })
                state.pending = Array((state.pending + batch.candidates.filter { !known.contains($0.title) }.shuffled()).prefix(Self.maximumPending))
                save()
                return true
            case .failure(let failure):
                failed(failure == .lagged ? HomePhotoBackoff.retryAfter(response.value(forHTTPHeaderField: "Retry-After")) : nil)
                return false
            }
        } catch {
            note(error, background: false)
            return false
        }
    }

    private func download(_ candidate: HomePhotoCandidate, background: Bool) async -> Download {
        guard let url = URL(string: candidate.imageURL), endpoints.allowsImage(url) else { return .skip }
        guard state.backoff.allows(at: now()) else { return .failed }
        do {
            let (file, response) = try await network.download(url, maxBytes: HomePhotoSource.maximumDownloadBytes,
                                                              background: background, accept: "image/jpeg,image/png")
            let type = response.value(forHTTPHeaderField: "Content-Type")?.lowercased().split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) }
            let size = await Task.detached(priority: .utility) { HomePhotoImage.dimensions(of: file) }.value
            guard !Task.isCancelled else { try? FileManager.default.removeItem(at: file); return .failed }
            guard type == "image/jpeg" || type == "image/png", let size, size.width >= 1280 else {
                try? FileManager.default.removeItem(at: file)
                return .skip
            }
            let name = "photo-\(UUID().uuidString.prefix(8).lowercased()).\(type == "image/png" ? "png" : "jpg")"
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try FileManager.default.moveItem(at: file, to: directory.appending(path: name))
            state.backoff.succeeded()
            return .slot(Slot(candidate: candidate, file: name, day: nil))
        } catch HomePhotoNetworkError.unusable {
            return .skip
        } catch HomePhotoNetworkError.tooLarge {
            return .skip
        } catch {
            note(error, background: background)
            return .failed
        }
    }

    /// Records a failed request. A photo fetched ahead that found no usable connection (a hotspot) isn't held against it.
    private func note(_ error: Error, background: Bool) {
        guard !Task.isCancelled, !(error is CancellationError) else { return }
        switch error as? HomePhotoNetworkError {
        case .transport where background: break
        case .status(_, let retryAfter): failed(retryAfter)
        default: failed(nil)
        }
    }

    private func failed(_ retryAfter: TimeInterval?) {
        state.backoff.failed(retryAfter: retryAfter, at: now())
        save()
    }

    // MARK: Disk

    /// Drops today's photo (its file can't be read), so the next refresh fetches another.
    func discardCurrent() {
        state.current = nil
        save()
        trim()
    }

    /// Deletes everything: the files, the candidates and the wait. Used when the photo is turned off.
    func removeEverything() {
        let task = running
        task?.cancel()
        removal = Task {
            await task?.value
            try? FileManager.default.removeItem(at: directory)
            state = State()
        }
    }

    /// Keeps today's and tomorrow's photo and the state file; whatever else is in the folder is deleted.
    func trim() {
        let keep = Set([Self.stateFile, state.current?.file, state.next?.file].compactMap { $0 })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] where !keep.contains(name) {
            try? FileManager.default.removeItem(at: directory.appending(path: name))
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? data.write(to: directory.appending(path: Self.stateFile), options: .atomic)
    }

    private static func load(_ directory: URL) -> State? {
        let url = directory.appending(path: stateFile)
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= maximumStateBytes,
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(State.self, from: data)
    }
}
