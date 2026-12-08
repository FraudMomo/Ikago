import SwiftUI

#if DEBUG
import AppKit

@MainActor
enum LayoutChecks {
    static var frames: [String: CGRect] = [:]
    /// How many views of each recorded name are on screen now (`frames` keeps a view's last frame after it goes); a
    /// name can be drawn twice (a list and its copy), so one going doesn't take the other with it.
    static var appeared: [String: Int] = [:]
    /// Recorded names whose views say they don't count now (`recordLayout(enabled: false)`).
    static var disabled: Set<String> = []
    static func isPresent(_ name: String) -> Bool { appeared[name, default: 0] > 0 && !disabled.contains(name) }
    /// List rows on screen whose content is taller than the row (the row clips it), by cell: what they hold and how much
    /// is cut. Reported by the rows themselves as they lay out (`OutlineHostingCell`).
    static var cutRows: [ObjectIdentifier: String] = [:]
    static func noteRow(_ cell: NSView, _ what: String, needs: CGFloat, has: CGFloat) {
        cutRows[ObjectIdentifier(cell)] = cell.window != nil && needs > has + 0.5
            ? "\(what) needs \(Int(needs.rounded())) pt, has \(Int(has.rounded()))" : nil
    }

    static func seed(_ controller: BrowserWindowController) {
        let state = controller.state
        for group in 0..<3 {
            let folder = state.createFolder(named: group == 0 ? "Imported Group" : "Research and Development \(group)")
            state.setFolderTag(folder.id, to: [.red, .blue, .purple][group])
            for index in 0..<6 {
                state.tabs.append(TabItem(url: "https://layout.invalid/\(group)/\(index)",
                    title: "A long imported tab title for window sizing \(group) · \(index)", spaceID: state.activeSpaceID, folderID: folder.id))
            }
        }
        for index in 0..<6 {
            state.tabs.append(TabItem(url: "https://layout.invalid/loose/\(index)", title: "A separate imported tab \(index)", spaceID: state.activeSpaceID))
        }
        controller.openPage(.settings)
        state.settingsCategory = .imports
        state.browserPreferences.sidebarTopTabs = true
    }

    static func run(_ controller: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST sizing \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        seed(controller)
        let state = controller.state
        state.glassLevel = .off
        for sidebar in [true, false] {
            state.sidebarVisible = sidebar
            for (width, height) in [(1512.0, 860.0), (700.0, 650.0), (480.0, 650.0)] {
                controller.window?.setContentSize(NSSize(width: width, height: height))
                try? await Task.sleep(for: .milliseconds(600))
                controller.window?.contentView?.layoutSubtreeIfNeeded()
                let strip = frames["sidebar-top-tabs"]
                // Without a docked sidebar the row starts after the traffic lights (which end 79 pt into the window).
                check(strip.map { $0.minX >= (sidebar ? 0 : 79) && $0.maxX <= width + 1 && $0.width >= 60 } == true,
                      "tab row stays clear of the traffic lights and inside \(Int(width)) pt, sidebar=\(sidebar)")
                let active = frames["active-tab"]
                let revealed = strip.flatMap { viewport in active.map { $0.minX >= viewport.minX - 4 && $0.maxX <= viewport.maxX + 4 } } == true
                if !revealed { print("IKTEST sizing bounds active=\(String(describing: active)) viewport=\(String(describing: strip))") }
                check(revealed, "active tab scrolls fully into view after appearance or resize")
                check(lightsCentered(controller, on: state.sidebarRowCenter), "traffic lights centre on the sidebar's top row")
                let settings = frames["settings-content"]
                check(settings.map { $0.width <= width + 1 && $0.minX >= -1 && $0.maxX <= width + 1 } == true,
                      "Settings viewport stays inside \(Int(width)) pt window, sidebar=\(sidebar)")
            }
        }
        state.sidebarVisible = true
        state.browserPreferences.sidebarTopTabs = nil
        controller.window?.setContentSize(NSSize(width: 1100, height: 750))
        try? await Task.sleep(for: .milliseconds(600))
        check(lightsCentered(controller, on: state.sidebarRowCenter), "traffic lights keep their centre without the tab row")
        state.chromeLayout.sidebarTop = ChromeItem.allCases
        try? await Task.sleep(for: .milliseconds(600))
        let fit = SidebarView.topRowFit(leading: state.chromeLayout.sidebarTopLeading.count, trailing: ChromeItem.allCases, state: state)
        check(fit.slots.map { $0 < ChromeItem.allCases.count } == true, "a crowded sidebar top row moves controls into More")
        // At the narrowest sidebar, the standard layouts' top row stays inside the sidebar's padding. Without a download
        // an earlier check left: its Downloads button joins the row for a while and doesn't fit at this width.
        DownloadCenter.shared.dismissToolbarButton()
        let width = state.sidebarWidth
        for layout in [ChromeLayout.addressInSidebar, .addressInBar] {
            state.chromeLayout = layout
            state.sidebarWidth = 200
            try? await Task.sleep(for: .milliseconds(500))
            if frames["sidebar-top-row"].map({ $0.width <= 180.5 }) != true {
                // What the row holds, to tell which control made it too wide.
                let fit = SidebarView.topRowFit(leading: state.chromeLayout.sidebarTopLeading.count, trailing: state.chromeLayout.sidebarTop, state: state)
                print("IKTEST sizing top row: leading=\(state.chromeLayout.sidebarTopLeading.map(\.rawValue)) trailing=\(state.chromeLayout.sidebarTop.map(\.rawValue)) fit=\(fit) lights=\(SidebarView.lightsReserve(state: state)) fullScreen=\(state.isFullScreen) frames=\(frames.filter { $0.key.hasPrefix("sidebar-top") })")
            }
            check(frames["sidebar-top-row"].map { $0.width <= 180.5 } == true,
                  "the sidebar's top row fits a 200 pt sidebar (\(frames["sidebar-top-row"]?.width ?? 0) pt)")
        }
        // Controls beside the traffic lights keep their whole width: a group there once shrank to a sliver.
        state.chromeLayout.sidebarTopLeading = [.menu]
        state.chromeLayout.sidebarTop = [.sidebarToggle]
        state.sidebarWidth = 240
        try? await Task.sleep(for: .milliseconds(500))
        let size = SidebarView.topRowFit(leading: 1, trailing: [.sidebarToggle], state: state).size
        check(frames["sidebar-top-leading"].map { $0.width >= 8 + size - 0.5 } == true,
              "controls beside the traffic lights show whole (\(frames["sidebar-top-leading"]?.width ?? 0) pt)")
        state.sidebarWidth = width
        for category in SettingsCategory.allCases {
            state.settingsCategory = category
            try? await Task.sleep(for: .milliseconds(150))
            check(frames["settings-content"].map { $0.minX >= -1 && $0.maxX <= 1101 } == true,
                  "\(category.title) stays contained in Settings")
        }
        state.chromeLayout = ChromeLayout()
        for essentials in [false, true] { await railWithManyTabs(controller, essentials: essentials, check: check) }
        print("IKTEST sizingchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }

    /// The icon sidebar in a short window with more tabs than fit, loose or essentials: the traffic lights' room and the
    /// sidebar button keep their places at the top, and the tab list keeps room of its own (the essentials scroll past
    /// their share). Essentials once took their whole height, and the rail's column ran up behind the lights with its foot
    /// pushed out of the window.
    private static func railWithManyTabs(_ controller: BrowserWindowController, essentials: Bool, check: (Bool, String) -> Void) async {
        let state = controller.state
        let saved = (state.browserPreferences.sidebarCompact, state.browserPreferences.showPinnedGrid)
        let count = essentials ? 24 : 40
        var added: [TabItem] = []
        for index in 0..<count {
            if let tab = state.newTab(url: "about:blank#many\(index)", select: false) { added.append(tab) }
        }
        if essentials { for tab in added { state.movePin(tab.id, intoGrid: true) } }
        state.browserPreferences.showPinnedGrid = true
        state.browserPreferences.sidebarCompact = true
        state.sidebarVisible = true
        controller.window?.setContentSize(NSSize(width: 1000, height: 600))
        try? await Task.sleep(for: .milliseconds(900))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let what = "\(count) \(essentials ? "essentials" : "tabs")"
        let toggle = frames["rail-sidebar-toggle"]
        check(toggle.map { $0.minY >= SidebarRail.lightsHeight - 1 && $0.maxY <= 600 } == true,
              "the icon sidebar's button stays under the traffic lights with \(what) (\(String(describing: toggle)))")
        let list = SidebarOutlineController.shown(in: controller.window)
        let room = list.map { $0.rail != nil ? $0.outlineView.visibleRect.height : 0 } ?? 0
        check(room >= 120, "the icon sidebar's tab list keeps room with \(what) (\(Int(room)) pt)")
        for tab in added { state.closeTab(tab.id, removingPin: true) }
        state.browserPreferences.sidebarCompact = saved.0
        state.browserPreferences.showPinnedGrid = saved.1
        try? await Task.sleep(for: .milliseconds(400))
    }

    /// The native buttons' vertical centre, from the window's top, matches `center`.
    private static func lightsCentered(_ controller: BrowserWindowController, on center: CGFloat) -> Bool {
        guard let window = controller.window, let root = window.contentView else { return false }
        return [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].allSatisfy { kind in
            guard let button = window.standardWindowButton(kind), !button.isHidden else { return true }
            let bounds = root.convert(button.bounds, from: button)
            let top = root.isFlipped ? bounds.midY : root.bounds.maxY - bounds.midY
            return abs(top - center) <= 1
        }
    }


    static func dump(_ controller: BrowserWindowController) {
        for key in frames.keys.sorted() {
            let r = frames[key]!
            print("IKTEST layout \(key) x=\(r.minX) y=\(r.minY) w=\(r.width) h=\(r.height)")
        }
        func inspect(_ view: NSView) {
            if let scroll = view as? NSScrollView, !scroll.isHiddenOrHasHiddenAncestor {
                let frame = scroll.convert(scroll.bounds, to: controller.window?.contentView)
                print("IKTEST native-scroll x=\(frame.minX) y=\(frame.minY) w=\(frame.width) h=\(frame.height)")
            }
            view.subviews.forEach(inspect)
        }
        if let root = controller.window?.contentView { inspect(root) }
    }
}
#endif
