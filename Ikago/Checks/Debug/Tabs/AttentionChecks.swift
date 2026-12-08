#if DEBUG
import AppKit

/// Unread badges: what titles say (`TabAttention(title:)`), a page whose title gains and loses a count, notification
/// dots, and the badge laid out in every place a tab is drawn: the full sidebar's rows and pinned grid, the icon
/// sidebar's tiles and Top Tabs.
@MainActor
enum AttentionChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST attention \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        func settle(_ ms: Int = 500) async { try? await Task.sleep(for: .milliseconds(ms)) }
        let state = browser.state, original = state.snapshot()
        defer { state.apply(original) }

        parsing(check)

        guard let tab = state.newTab(url: base + "/unread.html") else { return finish(failures) }
        await settle(2500)
        check(tab.title == "Test" && tab.attention == .none, "a page without news has no badge (title \"\(tab.title)\")")
        func setTitle(_ title: String) async {
            _ = try? await browser.content.controller(for: tab.id)?.page?.evaluate("document.title = \(String(reflecting: title)); 1")
            await settle(500)
        }

        state.sidebarVisible = true
        state.browserPreferences.sidebarCompact = nil
        LayoutSwitch.set(tabs: false, state: state)
        await setTitle("(3) Test")
        check(tab.attention == .count(3), "the page's title \"(3) Test\" gives the tab a count of 3 (\(tab.attention))")
        check(tab.attention.spokenLabel == "3 unread" && tab.spokenTitle == "(3) Test, 3 unread", "VoiceOver hears \"3 unread\"")
        await settle()
        let row = LayoutChecks.frames["sidebar-tab-\(tab.id)"]
        let badge = LayoutChecks.frames["attention-list-\(tab.id)"]
        check(LayoutChecks.isPresent("attention-list-\(tab.id)") && badge.map { $0.width > 8 && row.map(inside($0)) == true } == true,
              "the full sidebar's row shows the badge inside the row (\(String(describing: badge)) in \(String(describing: row)))")

        // Essentials in the full sidebar: the favicon's corner.
        state.browserPreferences.showPinnedGrid = true
        state.movePin(tab.id, intoGrid: true)
        await settle(800)
        check(corner("grid", of: tab, tile: "grid-tab-\(tab.id)"), "the pinned grid shows the badge at the icon's corner (\(String(describing: LayoutChecks.frames["attention-grid-\(tab.id)"])))")

        // The icon sidebar: an essential tile, then a loose tab's tile.
        state.browserPreferences.sidebarCompact = true
        await settle(900)
        check(corner("rail", of: tab, tile: "rail-tab-\(tab.id)"), "an essential in the icon sidebar shows the badge at the icon's corner")
        state.movePin(tab.id, intoGrid: false); state.togglePin(tab.id)
        await settle(900)
        check(!tab.pinned && corner("rail", of: tab, tile: "rail-tab-\(tab.id)"), "a loose tab in the icon sidebar shows the badge at the icon's corner")
        state.browserPreferences.sidebarCompact = nil

        // Top Tabs: a loose tab's row, and a pinned tab's icon.
        LayoutSwitch.set(tabs: true, state: state)
        await settle(900)
        check(LayoutChecks.isPresent("attention-top-\(tab.id)") && LayoutChecks.frames["attention-top-\(tab.id)"].map { $0.width > 8 } == true,
              "Top Tabs shows the badge in the tab's row")
        state.togglePin(tab.id)
        await settle(900)
        check(LayoutChecks.isPresent("attention-\(state.pinsInTabRow ? "top" : "rail")-\(tab.id)"), "Top Tabs shows the badge on a pinned tab")
        state.togglePin(tab.id)
        LayoutSwitch.set(tabs: false, state: state)
        await settle(900)

        // The title drops the count: the badge goes everywhere.
        await setTitle("Test")
        check(tab.attention == .none && !LayoutChecks.isPresent("attention-list-\(tab.id)"), "the title \"Test\" clears the badge")
        await setTitle("(120) Test")
        check(tab.attention == .count(120) && tab.attention.countText == "99+", "a count past 99 shows \"99+\"")
        await setTitle("* Test")
        check(tab.attention == .dot, "a leading marker gives a dot")
        await setTitle("Test")

        // Notification dots: only for a tab that isn't shown, until it is selected.
        let other = state.newTab(url: "about:blank#other")!
        state.select(other.id)
        tab.noteNotification(whileActive: state.activeTabID == tab.id)
        await settle()
        check(tab.attention == .dot && LayoutChecks.isPresent("attention-list-\(tab.id)"), "a notification from a background tab gives it a dot")
        state.select(tab.id)
        check(tab.attention == .none, "selecting the tab clears its dot")
        tab.noteNotification(whileActive: state.activeTabID == tab.id)
        check(tab.attention == .none, "a notification from the tab being looked at leaves no dot")
        state.select(other.id)
        tab.noteNotification(whileActive: false)
        await setTitle("(2) Test")
        check(tab.attention == .count(2), "a count wins over a notification's dot")
        await setTitle("Test")
        check(tab.attention == .none, "a count that drops to zero also ends the dot")
        tab.noteNotification(whileActive: false)
        tab.isHibernating = true
        check(tab.attention == .none, "a page that is gone has no badge")
        tab.isHibernating = false
        finish(failures)
    }

    /// Whether the badge `surface` is drawn and sits at the icon's top-trailing corner within its tile (a little past it).
    private static func corner(_ surface: String, of tab: TabItem, tile: String) -> Bool {
        guard LayoutChecks.isPresent("attention-\(surface)-\(tab.id)"), let badge = LayoutChecks.frames["attention-\(surface)-\(tab.id)"],
              let tile = LayoutChecks.frames[tile] else { return false }
        return badge.width > 8 && badge.maxX <= tile.maxX + 8 && badge.minX >= tile.minX && badge.minY >= tile.minY - 8 && badge.midY <= tile.midY
    }

    private static func inside(_ badge: CGRect) -> (CGRect) -> Bool {
        { $0.minX <= badge.minX && badge.maxX <= $0.maxX && $0.minY <= badge.minY && badge.maxY <= $0.maxY }
    }

    /// Titles in, attention out: counts, no counts, a count too large, and text that only looks like one.
    private static func parsing(_ check: (Bool, String) -> Void) {
        let cases: [(String, TabAttention)] = [
            ("(3) WhatsApp", .count(3)), ("(12) Messenger", .count(12)), ("[7] Chat", .count(7)), ("  (5) Discord | #general", .count(5)),
            ("(99+) Mail", .count(TabAttention.displayLimit + 1)), ("(0) WhatsApp", .none), ("WhatsApp", .none), ("", .none),
            ("Inbox (12) - me@example.com - Gmail", .count(12)), ("Inbox (0) - me@example.com - Gmail", .none),
            ("Posteingang (4) | Mail", .count(4)), ("Inbox (3)", .count(3)),
            ("Dune (2021) - Film", .none), ("Python (3) tutorial", .none), ("Inbox (3) tutorial", .none),
            ("* Slack | general | Team", .dot), ("! Slack", .dot), ("• Discord", .dot), ("*Slack", .none), ("Hello (3)", .none),
            ("(99999999999999999999999999) Huge", .count(TabAttention.largest)), ("(-3) Negative", .none), ("(3", .none), ("()", .none),
            ("(٣) Arabic digits", .none), ("(3\u{0}) Junk", .none), ("(\(String(repeating: "9", count: 5000))) Long", .none),
            ("((3)) Nested", .none), ("(1_000) Separators", .none),
        ]
        for (title, expected) in cases {
            let got = TabAttention(title: title)
            check(got == expected, "\"\(title.prefix(40))\" reads as \(expected) (\(got))")
        }
        var seed: UInt64 = 7
        var survived = 0
        for _ in 0..<2000 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let alphabet = Array("()[]0123456789+*!• -|Inbox\u{0}é٣")
            let text = String((0..<Int(seed >> 59) * 6).map { _ in
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return alphabet[Int(seed >> 33) % alphabet.count]
            })
            if case .count(let number) = TabAttention(title: text) { if number > 0 && number <= TabAttention.largest { survived += 1 } } else { survived += 1 }
        }
        check(survived == 2000, "random titles never read as a count out of range")
    }

    private static func finish(_ failures: Int) {
        print("IKTEST attentionchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }

    private static let examples: [(url: String, title: String, essential: Bool)] = [
        ("https://web.whatsapp.com/", "(3) WhatsApp", true), ("https://app.slack.com/", "* Slack | general | Team", true),
        ("https://telegram.org/", "(21) Telegram Web", true), ("https://www.wikipedia.org/", "Wikipedia", true),
        ("https://mail.google.com/", "Inbox (12) - me@example.com - Gmail", false), ("https://discord.com/", "(128) Discord | Friends", false),
        ("https://example.com/", "A page with a notification", false),
    ]
    private static var demoTabs: [TabItem] = []

    /// For windowshots: `attentiondemo` opens a tab for each kind of news, and `attentiondemo:news` gives them their
    /// titles once their pages have loaded, which would replace them.
    static func demo(_ browser: BrowserWindowController, news: Bool) {
        let state = browser.state
        guard news else {
            state.browserPreferences.showPinnedGrid = true
            demoTabs = examples.compactMap { example in
                guard let tab = state.newTab(url: example.url, select: false) else { return nil }
                if example.essential { state.movePin(tab.id, intoGrid: true) }
                return tab
            }
            return
        }
        for (tab, example) in zip(demoTabs, examples) {
            state.updateTitle(tabID: tab.id, title: example.title)
            if example.url.contains("example.com") { tab.noteNotification(whileActive: false) }
        }
    }
}
#endif
