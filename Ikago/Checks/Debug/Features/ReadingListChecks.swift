#if DEBUG
import AppKit

/// The Reading List (`ReadingItem`): adding a page (once), reading it from the list, marking it unread and removing it,
/// every window seeing the same list, the session keeping it, older sessions without one, and damaged entries dropped.
@MainActor
enum ReadingListChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ label: String) {
            print("IKTEST readinglist \(value ? "PASS" : "FAIL") \(label)")
            if !value { failures += 1 }
        }
        let state = browser.state, original = state.snapshot()
        defer {
            state.apply(original)
            print("IKTEST readinglistchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
        }
        state.readingList = []
        guard let tab = state.newTab(url: base + "/find.html") else { return check(false, "a page opens") }
        defer { state.closeTab(tab.id) }
        for _ in 0..<50 where tab.isLoading || tab.title.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        browser.addToReadingList(nil)
        browser.addToReadingList(nil)
        check(state.readingList.count == 1 && state.readingList.first?.url == tab.url && state.readingList.first?.read == nil
              && state.unreadCount == 1, "Add to Reading List saves the page once, unread")
        let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.addToReadingList(_:)), keyEquivalent: "")
        check(!browser.validateMenuItem(item) && item.title == "Added to Reading List", "the menu shows the page is already saved")

        let other = BrowserState(windowOf: state)
        state.windowStates.append(other)
        defer { state.windowStates.removeAll { $0 === other }; other.freezeForShutdown() }
        state.shareChanges()
        check(other.readingList == state.readingList, "every window sees the same list")

        browser.showReadingList(nil)
        try? await Task.sleep(for: .milliseconds(300))
        check(state.activeTab.flatMap { InternalPage(url: $0.url) } == .readingList, "Show Reading List opens its page")
        let id = state.readingList[0].id
        state.setRead(id, true)
        check(state.readingList[0].read != nil && state.unreadCount == 0 && other.readingList[0].read != nil, "a page read is marked read, in every window")
        state.setRead(id, false)
        check(state.unreadCount == 1, "Mark as Unread")

        // Saved with the session; an older session has none; damaged entries are left out, not the session.
        let saved = state.snapshot()
        let data = try? JSONEncoder().encode(saved)
        let back = data.flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
        check(back?.readingList == state.readingList, "the session keeps the list")
        var old = Session(); old.readingList = nil
        check(old.repaired().readingList == nil, "a session from before the Reading List still opens")
        var damaged = Session()
        damaged.readingList = [ReadingItem(url: "javascript:alert(1)", title: "x", added: 1), ReadingItem(url: "https://a.test/", title: "a", added: .nan),
                               ReadingItem(url: "https://b.test/", title: "b", added: 1, read: .infinity),
                               ReadingItem(url: "https://b.test/", title: "b again", added: 2)]
        let repaired = damaged.repaired().readingList
        check(repaired?.count == 1 && repaired?.first?.url == "https://b.test/" && repaired?.first?.read == nil, "damaged entries are dropped or fixed")

        let privateState = BrowserState(privateFrom: state)
        privateState.addToReadingList(tab)
        check(privateState.readingList.isEmpty, "private windows don't keep a reading list")

        state.removeFromReadingList([id])
        check(state.readingList.isEmpty && other.readingList.isEmpty, "Remove takes it out everywhere")
        if let page = state.activeTab, InternalPage(url: page.url) == .readingList { state.closeTab(page.id) }
    }
}
#endif
