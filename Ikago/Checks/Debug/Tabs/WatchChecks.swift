#if DEBUG
import AppKit

/// Watched pages: a background tab reloads on its interval, a changed page gets a dot that selecting the tab clears,
/// reflowed whitespace and an unchanged page don't, stopping ends the reloads, a watched tab doesn't sleep (and wakes
/// when it has no page), and the interval survives a saved session while older sessions load without it.
/// The fixture (`watch.html`) shows the text in the page's localStorage and counts its own loads there.
@MainActor
enum WatchChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST watch \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let state = browser.state, original = state.snapshot()
        defer { state.apply(original) }
        guard let tab = state.newTab(url: base + "/watch.html"), let other = state.newTab(url: "about:blank#other", select: false) else {
            print("IKTEST watchchecks FAIL failures=1")
            return
        }
        func page() -> WebTab? { browser.content.controller(for: tab.id)?.page }
        func store(_ key: String) async -> String? {
            try? await page()?.callAsync("return localStorage.getItem(\(String(reflecting: key))) || ''") as? String
        }
        func loads() async -> Int { await store("watchloads").flatMap(Int.init) ?? 0 }
        func setText(_ text: String) async {
            _ = try? await page()?.callAsync("localStorage.setItem('watchtext', \(String(reflecting: text))); return true")
        }
        func wait(seconds: Double, until done: () async -> Bool) async -> Bool {
            for _ in 0..<Int(seconds * 4) {
                if await done() { return true }
                try? await Task.sleep(for: .milliseconds(250))
            }
            return await done()
        }
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

        _ = await wait(seconds: 10) { await loads() >= 1 }
        state.select(other.id)
        check(!tab.isUnloaded && tab.watch == nil && browser.content.controller(for: tab.id)?.page != nil, "the fixture is open in the background")

        state.watch(tab.id, every: .testing)
        let first = await loads()
        check(tab.watch == .testing, "Watch for Changes sets the tab's interval")
        check(await wait(seconds: 15) { await loads() >= first + 2 }, "the page reloads in the background on its interval")
        await pause(2.5)
        check(tab.attention == .none, "an unchanged page gets no dot")

        await setText("second version")
        check(await wait(seconds: 15) { tab.attention == .dot }, "a changed page gets a dot")
        check(state.activeTabID == other.id, "the check never took the tab's place")
        state.select(tab.id)
        check(tab.attention == .none, "selecting the tab clears the dot")
        state.select(other.id)

        await setText("second   version\n\n")
        let before = await loads()
        _ = await wait(seconds: 15) { await loads() >= before + 1 }
        await pause(2.5)
        check(tab.attention == .none, "spacing alone is no change")

        // A watched tab doesn't sleep by itself, and one asleep wakes for its check.
        let memory = browser.content.memoryManagement
        state.browserPreferences.resourcePolicy = .balanced
        await memory.sleepIdleTabs(now: Date())
        await memory.sleepIdleTabs(now: Date().addingTimeInterval(3 * 3600))
        check(page() != nil && !tab.isHibernating, "a watched tab isn't put to sleep for being idle")
        browser.unloadTab(tab.id)
        check(page() == nil && tab.isHibernating, "a watched tab can still be put to sleep by hand")
        check(await wait(seconds: 15) { page() != nil && !tab.isHibernating }, "a sleeping watched tab wakes for its check")
        state.browserPreferences.resourcePolicy = .responsive
        check(tab.watch == .testing, "waking keeps the watch")

        // Stopping ends the reloads.
        state.watch(tab.id, every: nil)
        check(tab.watch == nil && !tab.hasChanged, "Stop Watching clears the watch")
        await pause(1)
        let stopped = await loads()
        await pause(9)
        check(await loads() == stopped, "a tab that isn't watched anymore stops reloading")

        // Saved sessions: the interval comes back, and sessions without it (or with one this build doesn't know) load.
        state.watch(tab.id, every: .testing)
        let session = state.snapshot()
        check(session.tabs.first { $0.id == tab.id }?.watch == WatchInterval.testing.rawValue, "the interval is saved with the tab")
        let encoded = (try? JSONEncoder().encode(session)) ?? Data()
        /// The session as JSON with each saved tab edited, read back.
        func edited(_ edit: (inout [String: Any]) -> Void) -> Session? {
            guard var object = (try? JSONSerialization.jsonObject(with: encoded)) as? [String: Any],
                  var tabs = object["tabs"] as? [[String: Any]] else { return nil }
            for index in tabs.indices { edit(&tabs[index]) }
            object["tabs"] = tabs
            return (try? JSONSerialization.data(withJSONObject: object)).flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
        }
        /// The watch the tab has after the session is taken on.
        func restored(_ saved: Session?) -> String {
            guard let saved else { return "unreadable" }
            state.apply(saved)
            return state.tab(tab.id)?.watch.map { "\($0.rawValue)" } ?? "none"
        }
        check(restored(try? JSONDecoder().decode(Session.self, from: encoded)) == "3", "a saved session restores the interval")
        check(restored(edited { $0["watch"] = nil }) == "none", "a session saved before watching loads, with nothing watched")
        check(restored(edited { $0["watch"] = 7 }) == "none", "an interval this build doesn't know is ignored")
        print("IKTEST watchchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }

    /// For window shots: a watched tab in the background whose page has changed, showing its dot.
    static func demo(_ browser: BrowserWindowController, base: String) async {
        let state = browser.state
        guard let tab = state.newTab(url: base + "/watch.html", select: false) else { return }
        try? await Task.sleep(for: .seconds(2))
        state.watch(tab.id, every: .testing)
        try? await Task.sleep(for: .seconds(2))
        _ = try? await browser.content.controller(for: tab.id)?.page?.callAsync("localStorage.setItem('watchtext', 'changed'); return true")
        for _ in 0..<60 where tab.attention != .dot { try? await Task.sleep(for: .milliseconds(250)) }
    }
}
#endif
