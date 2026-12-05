#if DEBUG
import AppKit

/// On Startup (`BrowserState.applyStartup`): Continue changes nothing, a new tab opens in front, the chosen pages open
/// with the first shown and are reused rather than opened again on the next launch, nothing saved is closed, and a
/// profile saved before the setting continues where it left off.
@MainActor
enum StartupChecks {
    static func run(_ c: BrowserWindowController) async {
        let state = c.state, original = state.snapshot()
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST startup \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        defer {
            state.apply(original)
            print("IKTEST startupchecks \(failures == 0 ? "PASS" : "FAIL")")
        }
        for n in 0..<3 { state.newTab(url: "https://example.com/saved-\(n)", select: n == 0) }
        let saved = Set(state.tabs.map(\.id)), active = state.activeTabID

        state.browserPreferences.onStartup = nil
        state.applyStartup()
        check(Set(state.tabs.map(\.id)) == saved && state.activeTabID == active, "unset continues where it left off")

        state.browserPreferences.onStartup = .newTab
        state.applyStartup()
        let added = Set(state.tabs.map(\.id)).subtracting(saved)
        check(added.count == 1 && added.contains(state.activeTabID ?? "") && saved.isSubset(of: Set(state.tabs.map(\.id))),
              "a new tab opens in front and every saved tab stays")

        state.browserPreferences.onStartup = .pages
        state.browserPreferences.startupPages = ["example.org", "https://example.com/saved-2"]
        let before = state.tabs.count
        state.applyStartup()
        check(state.tabs.count == before + 1 && state.activeTab?.url.contains("example.org") == true,
              "the chosen pages open, the first shown, and an open one is reused (\(state.tabs.count - before) opened)")
        state.applyStartup()
        check(state.tabs.count == before + 1, "the next launch opens them again in place, not twice")

        state.browserPreferences.onStartup = .freshStart
        if let keep = state.tabs.first(where: { $0.url.hasSuffix("saved-1") })?.id { state.togglePin(keep) }
        let pinned = Set(state.tabs.filter(\.pinned).map(\.id))
        state.applyStartup()
        let left = Set(state.tabs.map(\.id))
        check(!pinned.isEmpty && pinned.isSubset(of: left) && left.subtracting(pinned).count == 1
              && left.subtracting(pinned).contains(state.activeTabID ?? ""),
              "a fresh start keeps the pinned tabs and one new tab in front (\(left.count) tabs left)")
        check(state.closed.contains { $0.url.hasSuffix("saved-0") }, "and the closed tabs can be reopened")

        // A saved profile from before the setting, and one with a choice this version doesn't know.
        func decoded(_ startup: String?) -> BrowserPreferences? {
            guard let data = try? JSONEncoder().encode(BrowserPreferences()),
                  var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            object["onStartup"] = startup
            return (try? JSONSerialization.data(withJSONObject: object)).flatMap { try? JSONDecoder().decode(BrowserPreferences.self, from: $0) }
        }
        let old = decoded(nil)
        check(old != nil && old?.onStartup == nil, "a profile saved before the setting continues where it left off")
        check(decoded("somethingNew")?.onStartup == .continueSession, "an unknown choice reads as Continue and never fails the session")
    }
}
#endif
