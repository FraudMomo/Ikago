#if DEBUG
import AppKit

/// Design standard: nothing a Space has goes out of reach. In every layout (sidebar, icons, Top Tabs), with groups in the
/// tab row or the sidebar, essentials and New Tab on or off, and its pinned tabs, its groups or both hidden, each pinned tab and
/// group is on screen, or a control that shows it again is, and no list row is shorter than what it holds. Unhidden, every
/// one of them is on screen.
@MainActor
enum HiddenReachChecks {
    private enum Layout: String, CaseIterable { case sidebar, icons, tabs }
    private enum Hidden: String, CaseIterable { case none, pins, groups, both }

    static func run(_ browser: BrowserWindowController) async {
        let state = browser.state, saved = state.snapshot(), preferences = state.browserPreferences
        var failures = 0
        func check(_ value: Bool, _ label: String) {
            if !value { failures += 1 }
            print("IKTEST hiddenreach \(value ? "PASS" : "FAIL") \(label)")
        }
        let chromeLayout = state.chromeLayout
        defer {
            state.chromeLayout = chromeLayout
            LayoutSwitch.set(tabs: preferences.sidebarTopTabs == true, state: state)
            state.browserPreferences = preferences
            state.apply(saved)
        }

        // Two pins, a group above the New Tab line, a group among the tabs (as Top Tabs makes them), loose tabs.
        state.tabs = []; state.folders = []; state.splits = []
        state.sidebarVisible = true
        var pins: [TabItem] = []
        for index in 0..<2 {
            guard let tab = state.newTab(url: "https://reach.invalid/pin-\(index)") else { return }
            state.togglePin(tab.id)
            pins.append(tab)
        }
        guard let loose = state.newTab(url: "https://reach.invalid/loose"),
              let among = state.newTab(url: "https://reach.invalid/among"),
              let inside = state.newTab(url: "https://reach.invalid/inside") else { return }
        state.newTab(url: "https://reach.invalid/after")
        let above = state.createFolder(named: "Above")
        state.moveToFolder(inside.id, folderID: above.id)
        let between = state.createFolder(named: "Among", with: among.id)
        state.select(loose.id)
        let groups = [above, between]

        // Drawn, counted and of some size. (Not where: a frame in a view hosted on its own, as the Top Tabs rail is,
        // isn't updated when that host moves.)
        func onScreen(_ name: String) -> Bool {
            guard LayoutChecks.isPresent(name), let frame = LayoutChecks.frames[name] else { return false }
            return frame.width > 4 && frame.height > 4
        }
        func pinShown(_ tab: TabItem) -> Bool {
            ["rail-tab-", "grid-tab-", "sidebar-tab-", "top-tab-"].contains { onScreen($0 + tab.id) }
        }
        func groupShown(_ folder: TabFolder) -> Bool {
            ["rail-folder-", "sidebar-folder-", "top-chip-"].contains { onScreen($0 + folder.id) }
        }
        func showControl() -> Bool { ["show-hidden-sections", "show-hidden-groups"].contains(where: onScreen) }

        struct Setup: CustomStringConvertible {
            let layout: Layout, placement: GroupPlacement, essentials: Bool, newTab: Bool
            var description: String { "\(layout) groups=\(placement) essentials=\(essentials ? "on" : "off") newTab=\(newTab)" }
        }
        var setups: [Setup] = []
        for layout in Layout.allCases {
            for placement in layout == .tabs ? [GroupPlacement.topBar, .sidebar] : [.topBar] {
                for (essentials, newTab) in [(true, true), (false, true), (true, false)] {
                    setups.append(Setup(layout: layout, placement: placement, essentials: essentials, newTab: newTab))
                }
            }
        }
        func apply(_ setup: Setup) {
            LayoutSwitch.set(tabs: setup.layout == .tabs, state: state)
            state.browserPreferences.sidebarCompact = setup.layout == .icons ? true : nil
            state.sidebarVisible = true
            state.browserPreferences.groupPlacement = setup.placement == .topBar ? nil : setup.placement
            state.browserPreferences.showPinnedGrid = setup.essentials ? nil : false
            state.chromeLayout.sidebarShowsNewTab = setup.newTab
        }
        func hide(_ hidden: Hidden) {
            state.setRailPinsHidden(hidden == .pins || hidden == .both)
            state.setSpaceGroupsHidden(hidden == .groups || hidden == .both)
        }
        func checkReach(_ label: String) {
            let control = showControl()
            let cut = LayoutChecks.cutRows.values.sorted()
            check(cut.isEmpty, "\(label): no row is cut\(cut.isEmpty ? "" : " (" + cut.joined(separator: "; ") + ")")")
            for pin in pins { check(pinShown(pin) || control, "\(label): a pinned tab is on screen or can be shown again") }
            for group in groups {
                check(groupShown(group) || control, "\(label): group \(group.name) is on screen or can be shown again")
            }
        }

        // Hidden in each setup.
        for setup in setups {
            apply(setup)
            for hidden in Hidden.allCases {
                hide(hidden)
                try? await Task.sleep(for: .milliseconds(450))
                checkReach("\(setup) hidden=\(hidden)")
            }
            // Shown again, all of them are on screen.
            hide(.none)
            try? await Task.sleep(for: .milliseconds(450))
            check(pins.allSatisfy(pinShown), "\(setup): shown again, every pinned tab is on screen")
            check(groups.allSatisfy(groupShown), "\(setup): shown again, every group is on screen")
        }
        // Hidden first, then the setup changed under it (Top Tabs, then pins and groups moved to the sidebar).
        for hidden in Hidden.allCases where hidden != .none {
            hide(hidden)
            for setup in setups {
                apply(setup)
                try? await Task.sleep(for: .milliseconds(450))
                checkReach("hidden=\(hidden), then \(setup)")
            }
        }
        hide(.none)
        print("IKTEST hiddenreachchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
