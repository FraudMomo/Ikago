#if DEBUG
import AppKit

/// Find in All Tabs (`TabFinder`): every awake tab is searched for its text, a sleeping one by title and address, Match
/// Case narrows it, odd text can't break the script, and choosing a result brings that tab forward finding the same text.
/// Uses `find.html` at `base` (four "apple"s, one of them "Apple").
@MainActor
enum FindInTabsChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ label: String) {
            print("IKTEST findtabs \(value ? "PASS" : "FAIL") \(label)")
            if !value { failures += 1 }
        }
        defer { print("IKTEST findtabschecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)") }
        func wait(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
            for _ in 0..<Int(seconds * 10) { if condition() { return true }; try? await Task.sleep(for: .milliseconds(100)) }
            return condition()
        }
        let state = browser.state, find = browser.find
        guard let fruit = state.newTab(url: base + "/find.html"), let other = state.newTab(url: base + "/?plain") else {
            return check(false, "the fixtures open")
        }
        guard let asleep = state.newTab(url: base + "/?apple-orchard", select: false) else { return check(false, "a third tab opens") }
        defer { for tab in [fruit, other, asleep] { state.closeTab(tab.id) } }
        _ = await wait(8) { !(state.tab(fruit.id)?.isLoading ?? true) && !(state.tab(other.id)?.isLoading ?? true) }
        try? await Task.sleep(for: .milliseconds(500))
        state.tab(asleep.id)?.isHibernating = true

        browser.showFindBar()
        find.matchCase = false
        find.text = "apple"
        find.allTabs = true
        check(await wait(6) { !find.searchingTabs && !find.tabResults.isEmpty }, "All Tabs lists results under the find bar")
        let page = find.tabResults.first { $0.tabID == fruit.id }
        check(page?.count == 4 && page?.snippets.first?.match.lowercased() == "apple" && page?.snippets.count == 2,
              "a page's matches are counted, with where they are")
        check(!find.tabResults.contains { $0.tabID == other.id }, "a page without the text isn't listed")
        check(find.tabResults.first { $0.tabID == asleep.id }.map { $0.titleOnly && $0.count == 0 } == true, "a sleeping tab is found by its address")
        check(find.tabResults.first?.tabID == fruit.id, "the page with the most matches comes first")

        find.matchCase = true
        find.text = "Apple"
        check(await wait(6) { !find.searchingTabs && find.tabResults.first { $0.tabID == fruit.id }?.count == 1 }, "Match Case counts only exact matches")
        find.matchCase = false

        let tricky = #"a"b'c\`${x}</script>"#
        let answer = try? await browser.content.controllers[fruit.id]?.page?.callAsync(TabFinder.body(tricky, matchCase: false)) as? [String: Any]
        check((answer?["count"] as? NSNumber)?.intValue == 0, "quotes and script text in the search can't break out of it")

        find.text = "apple"
        _ = await wait(6) { !find.searchingTabs && find.tabResults.contains { $0.tabID == fruit.id } }
        state.select(other.id)
        try? await Task.sleep(for: .milliseconds(300))
        find.onOpenTabResult(fruit.id)
        check(await wait(4) { state.activeTabID == fruit.id && browser.chrome.showFind && find.text == "apple" && find.allTabs },
              "choosing a result shows its tab, finding the same text, with the list still open")
        check(await wait(4) { find.matchCount > 0 }, "the tab finds its matches")
        find.allTabs = false
        check(find.tabResults.isEmpty, "turning All Tabs off clears the list")
        browser.closeFindBar()
    }
}
#endif
