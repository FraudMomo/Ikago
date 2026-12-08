#if DEBUG
import AppKit

/// The page tools (Bookmarks, Notes, Page Assistant): new profiles place them in every layout, saved layouts stay as
/// they were, and "Pin as Tab" makes exactly one pinned tab per page, shown again when repeated.
@MainActor
enum ToolPinChecks {
    static func run(_ browser: BrowserWindowController) async {
        let state = browser.state, original = state.snapshot()
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST toolpin \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        defer { state.apply(original) }

        // Defaults: the full sidebar's bottom row, the icon sidebar's foot and Top Tabs' toolbar all have the tools.
        let tools = ChromeLayout.tools
        func has(_ items: [ChromeItem]) -> Bool { tools.allSatisfy(items.contains) }
        let inSidebar = ChromeLayout.addressInSidebar, inBar = ChromeLayout.addressInBar
        check(has(inSidebar.sidebarBottom) && has(inSidebar.rail), "with the address in the sidebar, its full and icon sidebars have Bookmarks, Notes and the Page Assistant")
        check(inSidebar.sidebarBottom.first == .spaces && inSidebar.sidebarBottom.last == .settings, "the bottom row keeps Spaces first and Settings last")
        check(has(inBar.toolbarTrailing) && inBar.toolbarTrailing.first == .siteInfo && has(inBar.abovePageTrailing),
              "with the address in a bar (Top Tabs, or above the page) the tools follow Site & Extensions beside it")
        check(!tools.contains { inBar.sidebarBottom.contains($0) || inBar.rail.contains($0) }, "and the sidebars don't repeat them")

        // A saved layout that has none of them stays as it was, through a session round trip.
        let saved = try? JSONDecoder().decode(ChromeLayout.self, from: Data(#"{"sidebarBottom":["spaces"],"rail":["newTab"],"toolbarTrailing":["share"]}"#.utf8))
        let restored = BrowserState(store: SessionStore(directory: SessionStore.testDirectory.appending(path: "ToolPin")))
        defer { restored.saveTask?.cancel() }
        state.chromeLayout = saved ?? ChromeLayout()
        restored.apply(state.snapshot())
        check(saved != nil && restored.chromeLayout == saved && !tools.contains { restored.chromeLayout.contains($0) },
              "a saved layout without the tools is not changed for them")

        // Pin as Tab.
        check(ChromeItem.menu.pinnablePage == nil
              && [ChromeItem.bookmarks, .notes, .history, .downloads, .assistant].compactMap(\.pinnablePage) == [.bookmarks, .notes, .history, .downloads, .assistant],
              "only the page buttons and the Page Assistant offer Pin as Tab")
        func pinned(_ page: InternalPage) -> [TabItem] { state.pinnedTabs.filter { $0.url == page.url } }
        let before = state.tabs.count
        for page in [InternalPage.bookmarks, .notes, .history, .downloads] {
            browser.pinPage(page)
            let tab = pinned(page).first
            check(pinned(page).count == 1 && tab?.id == state.activeTabID && tab?.pinAsRow == false,
                  "Pin as Tab makes one pinned, selected \(page.title) tab that is an Essentials tile")
            let id = tab?.id
            state.select(state.tabs.first { !$0.pinned }?.id ?? id!)
            browser.pinPage(page)
            check(pinned(page).count == 1 && pinned(page).first?.id == id && state.activeTabID == id,
                  "pinning \(page.title) again shows the same tab")
        }
        check(state.tabs.count == before + 4, "four pages made four tabs")

        // An open tab of the page is pinned, not copied.
        state.togglePin(pinned(.history)[0].id)
        let open = state.tabs.first { $0.url == InternalPage.history.url }!
        browser.pinPage(.history)
        check(open.pinned && state.tabs.filter { $0.url == InternalPage.history.url }.count == 1, "an open page tab is pinned as it is")

        // Without Essentials it is a row; Notes, pinned, opens as that tab rather than a second one.
        state.togglePin(open.id)
        state.browserPreferences.showPinnedGrid = false
        browser.pinPage(.history)
        check(open.pinned && open.pinAsRow, "without Essentials the pin is a row")
        state.browserPreferences.showPinnedGrid = nil
        browser.pinPage(.notes)
        let notes = state.tabs.first { $0.url == InternalPage.notes.url }
        state.select(state.tabs.first { !$0.pinned }?.id ?? open.id)
        browser.openPage(.notes)
        check(state.activeTab === notes && state.tabs.filter { $0.url == InternalPage.notes.url }.count == 1,
              "Notes' button shows its pinned tab")

        // The command bar's commands.
        let commands = PaletteAction.builtIn.filter { $0.selector == #selector(BrowserWindowController.pinPageNamed(_:)) }
        check(commands.count == 5 && commands.allSatisfy { InternalPage(rawValue: $0.argument ?? "") != nil },
              "the command bar has Pin as Tab for the five pages")
        for command in commands { command.perform(in: browser.window) }
        check([InternalPage.bookmarks, .notes, .history, .downloads, .assistant].allSatisfy { pinned($0).count == 1 }, "its commands pin each page once")
        print("IKTEST toolpinchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
