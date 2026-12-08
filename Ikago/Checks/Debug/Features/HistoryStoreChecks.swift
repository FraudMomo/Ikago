#if DEBUG
import Foundation

/// History's own store (`HistoryStore`): changes go to the journal, removals rewrite without the journal, a record cut
/// short or a damaged file costs only itself, a session's history from before the store moves over, and a full
/// history (`HistoryStore.maxVisits`) still loads, saves, types and lists quickly.
@MainActor
enum HistoryStoreChecks {
    static func run() async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST historystore \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let root = FileManager.default.temporaryDirectory.appending(path: "IkagoHistoryStore-\(UUID())")
        defer {
            try? FileManager.default.removeItem(at: root)
            print("IKTEST historystorechecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
        }
        let now = UInt64(Date().timeIntervalSince1970 * 1000)
        func visit(_ i: Int, _ time: UInt64? = nil) -> Visit {
            Visit(url: "https://site\(i % 500).example/page/\(i)", title: "Page \(i)", time: time ?? now - UInt64(i) * 60_000, visits: 1 + i % 5)
        }
        func load(_ directory: URL) async -> [Visit] {
            await withCheckedContinuation { done in HistoryStore(directory: directory).load { done.resume(returning: $0) } }
        }
        func exists(_ directory: URL, _ name: String) -> Bool { FileManager.default.fileExists(atPath: directory.appending(path: name).path) }

        // Changes go to the journal; loading folds it into the file.
        let plain = root.appending(path: "plain")
        let store = HistoryStore(directory: plain)
        check(await withCheckedContinuation { done in store.load { done.resume(returning: $0) } }.isEmpty, "a new profile has no history")
        var list = [visit(1), visit(2)]
        store.save(list); store.wait()
        check(exists(plain, "history.journal") && !exists(plain, "history.sealed"), "a change is appended to the journal, not a rewrite")
        list[0].time += 1000; list[0].title = "Renamed"
        store.save(list); store.wait()
        check(HistoryStore.onDisk(in: plain).count == 3, "a changed entry adds a record, the rest isn't written again")
        var loaded = await load(plain)
        check(loaded == HistoryStore.ordered(list), "loading reads the journal back, newest first")
        check(exists(plain, "history.sealed") && !exists(plain, "history.journal"), "loading folds the journal into the file")

        // Removing rewrites the file and leaves no journal holding what was removed.
        let removing = HistoryStore(directory: plain)
        _ = await withCheckedContinuation { done in removing.load { done.resume(returning: $0) } }
        removing.save([list[0], visit(3)]); removing.wait()
        removing.save([list[0]]); removing.wait()
        check(!exists(plain, "history.journal") && !HistoryStore.onDisk(in: plain).contains { $0.url == visit(3).url || $0.url == visit(2).url },
              "removing rewrites the file, nothing removed stays in a journal")

        // A record cut short (a crash mid-write) ends the journal; what came before it stays.
        let torn = root.appending(path: "torn")
        let tornStore = HistoryStore(directory: torn)
        _ = await withCheckedContinuation { done in tornStore.load { done.resume(returning: $0) } }
        tornStore.save([visit(1)]); tornStore.wait()
        let handle = try? FileHandle(forWritingTo: torn.appending(path: "history.journal"))
        _ = try? handle?.seekToEnd(); try? handle?.write(contentsOf: Data([0, 0, 1, 0, 9, 9, 9])); try? handle?.close()
        loaded = await load(torn)
        check(loaded.map(\.url) == [visit(1).url], "a record cut short is ignored, earlier records load")

        // A file that can't be read is kept aside, never overwritten, and history goes on from the journal.
        try? Data("not history".utf8).write(to: torn.appending(path: "history.sealed"))
        let tornAgain = HistoryStore(directory: torn)
        _ = await withCheckedContinuation { done in tornAgain.load { done.resume(returning: $0) } }
        tornAgain.save([visit(5)]); tornAgain.wait()
        loaded = await load(torn)
        let kept = (try? FileManager.default.contentsOfDirectory(atPath: torn.path))?.contains { $0.hasPrefix("history.unreadable-") } == true
        check(kept && loaded.map(\.url) == [visit(5).url], "an unreadable file is kept aside and history continues")

        // A session saved before the store: its history moves over, and the session stops carrying it.
        let legacy = root.appending(path: "legacy")
        var session = Session()
        session.history = (0..<300).map { visit($0) }
        SessionStore(directory: legacy).saveAndWait(session)
        let state = BrowserState(store: SessionStore(directory: legacy))
        await state.historyLoadedForChecks()
        check(state.history.count == 300, "a session's history from before the store is kept")
        state.saveNow()
        let saved: Session? = if case .loaded(let s) = SessionStore(directory: legacy).load() { s } else { nil }
        check(saved?.history.isEmpty == true && HistoryStore.onDisk(in: legacy).count == 300, "it moves to the history store and out of the session")
        state.freezeForShutdown()
        let reopened = BrowserState(store: SessionStore(directory: legacy))
        await reopened.historyLoadedForChecks()
        check(reopened.history == state.history, "reopening the profile restores the same history")
        reopened.freezeForShutdown()

        // A full history: loads, saves, records a visit, types and lists quickly.
        let full = root.appending(path: "full")
        let many = (0..<HistoryStore.maxVisits).map { visit($0) }
        let fullStore = HistoryStore(directory: full)
        _ = await withCheckedContinuation { done in fullStore.load { done.resume(returning: $0) } }
        var started = Date()
        fullStore.saveAndWait(many)
        let saveTime = Date().timeIntervalSince(started)
        started = Date()
        loaded = await load(full)
        let loadTime = Date().timeIntervalSince(started)
        check(loaded.count == HistoryStore.maxVisits, "a full history of \(HistoryStore.maxVisits) pages loads")
        check(saveTime < 2 && loadTime < 2, "saving and loading it is quick (save \(ms(saveTime)), load \(ms(loadTime)))")
        // At the limit the oldest page falls off as a new one comes in: that is a change, not a removal.
        let next = fullStore
        _ = await withCheckedContinuation { done in next.load { done.resume(returning: $0) } }
        next.saveAndWait([visit(-1, now + 1000)] + loaded.dropLast())
        check(exists(full, "history.journal") && HistoryStore.onDisk(in: full).count == HistoryStore.maxVisits + 1,
              "a visit at the limit is appended, the oldest page dropped without a rewrite")

        let big = BrowserState(store: SessionStore(directory: root.appending(path: "big")))
        await big.historyLoadedForChecks()
        big.history = many
        guard let tab = big.newTab(url: "https://typed.example/") else { return check(false, "a tab opens") }
        started = Date()
        for i in 0..<20 { big.recordVisit(tabID: tab.id, url: "https://typed.example/\(i)") }
        let recordTime = Date().timeIntervalSince(started) / 20
        check(big.history.count == HistoryStore.maxVisits && big.history.first?.url == "https://typed.example/19", "a visit at the limit goes first and keeps the limit")
        check(recordTime < 0.02, "recording a visit stays quick (\(ms(recordTime)) each)")
        let engine = OmniboxEngine(state: big)
        _ = engine.matches(for: OmniboxInput("p", engine: big.searchEngine, allowsInline: true), remote: [], zeroSuggest: false)  // builds the index
        started = Date()
        var found = 0
        for text in ["s", "si", "site", "site4", "site42", "page 9"] {
            found += engine.matches(for: OmniboxInput(text, engine: big.searchEngine, allowsInline: true), remote: [], zeroSuggest: false).count
        }
        let typeTime = Date().timeIntervalSince(started) / 6
        check(found > 0 && typeTime < 0.05, "address bar suggestions keep up with typing (\(ms(typeTime)) a key)")
        started = Date()
        let groups = HistoryGroup.build(big.history, query: "", by: .date)
        let groupTime = Date().timeIntervalSince(started)
        started = Date()
        let searched = HistoryGroup.build(big.history, query: "page 42", by: .site)
        let searchTime = Date().timeIntervalSince(started)
        check(groups.count >= 60 && groups.first?.title == "Today", "the History page groups a full history by day")
        check(!searched.isEmpty && groupTime < 0.5 && searchTime < 0.5, "grouping and searching it is quick (by day \(ms(groupTime)), search \(ms(searchTime)))")
        big.freezeForShutdown()
    }

    private static func ms(_ seconds: TimeInterval) -> String { String(format: "%.1f ms", seconds * 1000) }
}
#endif
