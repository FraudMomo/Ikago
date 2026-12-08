#if DEBUG
import AppKit

/// Split view under Top Tabs, and under the Sidebar layout's address bar above the page: each visible pane has its own bar
/// and the page fills the rest of the pane; the address bar above the page gives way; leaving split view removes the bars
/// and the page fills its pane again. Top Tabs' panes round their tops and keep the window's square bottom; the Sidebar
/// layout's round all four corners in the card's margins.
@MainActor
enum PaneBarChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST panebar \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let state = browser.state
        let wasTabs = state.usesTabsLayout, addressAbove = state.browserPreferences.addressAbovePage
        // The corners a pane rounds (`WebTabContainerView.round`; panes aren't flipped, so minY is the bottom).
        let top: CACornerMask = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        let all: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        LayoutSwitch.set(tabs: true, state: state)
        _ = state.newTab(url: "about:blank#left")
        _ = state.newTab(url: "about:blank#right")
        try? await Task.sleep(for: .milliseconds(800))
        browser.splitView(nil)
        try? await Task.sleep(for: .milliseconds(1200))
        let visible = state.visibleTabIDs.compactMap { browser.content.controllers[$0] }
        check(state.showsPaneBars && visible.count == 2, "split view in Top Tabs shows pane bars")
        for controller in visible {
            let host = controller.hostView
            let filled = host.subviews.filter { $0 !== controller.paneBar && $0.autoresizingMask.contains([.width, .height]) }
            check(controller.paneBar?.superview === host && controller.paneBar?.frame.maxY == host.bounds.maxY,
                  "the bar sits along the pane's top")
            check(!filled.isEmpty && filled.allSatisfy { $0.frame.maxY <= host.bounds.height - state.tabsToolbarHeight + 0.5 },
                  "the page fills the pane below its bar")
            check(host.layer?.cornerRadius == Radius.card && host.layer?.maskedCorners == top,
                  "a Top Tabs pane rounds its top and keeps the window's square bottom")
        }

        // The Sidebar layout with the address bar above the page: the same bars, in place of its one bar.
        state.browserPreferences.addressAbovePage = true
        LayoutSwitch.set(tabs: false, state: state)
        try? await Task.sleep(for: .milliseconds(1200))
        let sidebarPanes = state.visibleTabIDs.compactMap { browser.content.controllers[$0] }
        check(state.showsPaneBars && !state.showsPageBarAbove && sidebarPanes.count == 2,
              "split view under the Sidebar layout's address bar shows pane bars instead")
        check(sidebarPanes.allSatisfy { $0.paneBar?.superview === $0.hostView && $0.hostView.barHeight == state.tabsToolbarHeight },
              "each Sidebar layout pane has its bar")
        check(sidebarPanes.allSatisfy { $0.hostView.layer?.cornerRadius == state.pageCornerRadius && $0.hostView.layer?.maskedCorners == all },
              "the Sidebar layout's panes round all four corners")
        // Each pane's bar takes its own page's color, whatever Ikago's mode.
        if let pane = sidebarPanes.first(where: { $0.tab.id != state.activeTabID }) ?? sidebarPanes.last {
            let before = pane.tab.themeColor
            pane.tab.themeColor = .white
            check(state.themeColor(of: pane.tab) != nil, "a pane's bar takes its own page's color")
            pane.tab.themeColor = before
            // A click on the pane's handle (not a drag) focuses that pane and its page.
            if let other = sidebarPanes.first(where: { $0.tab.id != state.activeTabID }) {
                other.setHeaderVisible(true)
                other.header?.handle.onClick()
                try? await Task.sleep(for: .milliseconds(300))
                let responder = browser.window?.firstResponder as? NSView
                check(state.activeTabID == other.tab.id && responder.map { $0.isDescendant(of: other.hostView) } == true,
                      "clicking a pane's handle focuses that pane's page")
                other.setHeaderVisible(false)
            }
        }
        LayoutSwitch.set(tabs: true, state: state)
        state.browserPreferences.addressAbovePage = addressAbove
        try? await Task.sleep(for: .milliseconds(800))

        if let id = state.activeTabID { state.unsplitGroup(containing: id) }
        try? await Task.sleep(for: .milliseconds(1000))
        let alone = browser.activeController
        check(!state.showsPaneBars && alone?.paneBar == nil && alone?.hostView.barHeight == 0, "leaving split view removes the bars")
        LayoutSwitch.set(tabs: wasTabs, state: state)
        print("IKTEST panebarchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
