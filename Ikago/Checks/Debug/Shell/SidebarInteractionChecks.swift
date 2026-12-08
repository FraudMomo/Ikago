#if DEBUG
import AppKit

@MainActor
enum SidebarInteractionChecks {
    static func run(_ browser: BrowserWindowController) async {
        let state = browser.state, original = state.snapshot(), size = browser.window?.contentView?.bounds.size
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST sidebarinteraction \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        defer {
            browser.dismissCommandPalette(); state.apply(original)
            if let size { browser.window?.setContentSize(size) }
        }
        guard let window = browser.window, let root = window.contentView else { return }
        window.makeKeyAndOrderFront(nil)
        // The Sidebar layout: Top Tabs' page has no margin above it to drag by.
        state.browserPreferences.sidebarTopTabs = nil
        state.sidebarVisible = true; state.glassLevel = .off
        state.browserPreferences.searchEngineAutocomplete = false
        _ = state.newTab(url: InternalPage.history.url)
        try? await Task.sleep(for: .milliseconds(700))
        let probe = AddressClickProbe(frame: NSRect(x: 0, y: 0, width: 12, height: 12))
        root.addSubview(probe)
        defer { probe.removeFromSuperview() }
        func click(at location: NSPoint) {
            let local = root.convert(location, from: nil)
            probe.setFrameOrigin(NSPoint(x: local.x - 6, y: local.y - 6))
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1) { window.sendEvent(event) }
            }
        }
        func regions(in view: NSView) -> [AddressRegionView] {
            (view as? AddressRegionView).map { [$0] } ?? view.subviews.flatMap { regions(in: $0) }
        }
        for layout in ["sidebar"] {
            for style in AddressStyle.allCases {
                state.addressStyle = style
                browser.showCommandPalette(newTab: false)
                browser.palette.userEdited("sidebar interaction")
                try? await Task.sleep(for: .milliseconds(500))
                let surfaces = regions(in: root).filter { !$0.visibleRect.isEmpty && !$0.isHiddenOrHasHiddenAncestor }
                check(!surfaces.isEmpty, "\(layout)/\(style) field and popup expose interaction regions")
                for surface in surfaces {
                    click(at: surface.convert(NSPoint(x: surface.bounds.midX, y: surface.bounds.midY), to: nil))
                    check(browser.isEditingAddress && browser.palette.query == "sidebar interaction",
                          "\(layout)/\(style) clicks inside address surfaces preserve editing and query")
                }
                let outside = root.convert(NSPoint(x: 20, y: root.isFlipped ? root.bounds.height - 60 : 60), to: nil)
                let delivered = probe.clicks
                // A point inside the sidebar, outside its address and suggestions.
                click(at: outside)
                check(!browser.isEditingAddress, "\(layout)/\(style) click outside dismisses the popup")
                check(probe.clicks == delivered + 1, "the dismissal click is still delivered to its original control")
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        for visible in [true, false] {
            state.sidebarVisible = visible
            // The margin above the page moves the window (`WindowDragArea` behind the page card).
            for width in [1100.0, 600.0] {
                window.setContentSize(NSSize(width: width, height: 750))
                try? await Task.sleep(for: .milliseconds(300))
                guard let page = LayoutChecks.frames["content"] else { check(false, "the page is on screen"); continue }
                let top = NSPoint(x: page.midX, y: page.minY - state.pageMargin / 2)
                let point = NSPoint(x: top.x, y: root.isFlipped ? top.y : root.bounds.height - top.y)
                let hit = root.hitTest(root.convert(point, to: root.superview))
                check(hit is WindowDragArea.DragView, "the margin above the page moves the window at \(Int(width)) pt, sidebar=\(visible)")
            }
        }
        // Top Tabs: the strip above the tabs moves the window; the tabs themselves stay tabs.
        state.browserPreferences.sidebarTopTabs = true
        window.setContentSize(NSSize(width: 1100, height: 750))
        try? await Task.sleep(for: .milliseconds(500))
        func hit(_ x: CGFloat, _ y: CGFloat) -> NSView? {
            root.hitTest(root.convert(NSPoint(x: x, y: root.isFlipped ? y : root.bounds.height - y), to: root.superview))
        }
        let tabTop = SidebarTopTabs.height(state) - SidebarTopTabs.tabHeight
        for y in stride(from: 1, to: tabTop, by: 3) {
            let blocked = stride(from: 4, to: root.bounds.width - 4, by: 12).filter { !(hit($0, y) is WindowDragArea.DragView) }
            check(blocked.isEmpty, "\(Int(y)) pt from the top moves the window across the tab row (blocked at x=\(blocked.map { "\(Int($0)):\(hit($0, y).map { String(describing: type(of: $0)) } ?? "nil")" }))")
        }
        let tabY = SidebarTopTabs.height(state) - SidebarTopTabs.tabHeight / 2
        check(stride(from: 4, to: root.bounds.width - 4, by: 12).contains { !(hit($0, tabY) is WindowDragArea.DragView) },
              "the tabs themselves are not window drags")
        // The line above New Tab: while the groups are hidden a click on it shows them; only the row under it opens a tab.
        state.browserPreferences.sidebarTopTabs = false
        state.sidebarVisible = true
        let folder = state.createFolder(named: "Hidden", with: state.newTab(url: "about:blank#hidden-group", select: false)?.id)
        state.setSpaceGroupsHidden(true)
        try? await Task.sleep(for: .milliseconds(900))
        if let list = SidebarOutlineController.shown(in: window)?.outlineView,
           let divider = (0..<list.numberOfRows).first(where: { (list.item(atRow: $0) as? OutlineNode)?.row.kind == .divider }) {
            let tabs = state.tabs.count
            list.onClick?(divider, OutlineNewTabRow.lineBand / 2)
            check(!state.hidesSpaceGroups && state.tabs.count == tabs, "a click on the hidden groups' line shows them and opens no tab")
            state.setSpaceGroupsHidden(false)
            browser.dismissCommandPalette()
            list.onClick?(divider, OutlineNewTabRow.lineBand + 10)
            check(browser.isEditingAddress || state.tabs.count == tabs + 1, "a click on the New Tab row under it opens a new tab")
            browser.dismissCommandPalette()
        } else {
            check(false, "the sidebar lists the New Tab row")
        }
        state.deleteFolder(folder.id)
        // The floating command bar covers the tabs; as Ikago Home's search field it doesn't, so the tab can be closed.
        browser.showCommandBar()
        check(browser.chrome.coversTabs, "the floating command bar covers the tabs")
        browser.dismissCommandPalette()
        let mode = state.newTabMode
        state.newTabMode = .home
        browser.newTab()
        check(browser.chrome.showPalette && !browser.chrome.coversTabs, "a new Home tab's search field leaves the tabs' hover and ×")
        browser.dismissCommandPalette()
        state.newTabMode = mode

        // Sweeping the pointer over full sidebar rows isolates hover to the row chrome without rebuilding TabRowView.
        state.browserPreferences.sidebarTopTabs = nil
        state.browserPreferences.sidebarCompact = nil
        state.sidebarVisible = true
        var hoverTabs: [TabItem] = []
        for i in 0..<8 { if let t = state.newTab(url: "about:blank#hover\(i)", select: false) { hoverTabs.append(t) } }
        try? await Task.sleep(for: .milliseconds(500))
        RenderProbe.counts = [:]
        if let list = SidebarOutlineController.shown(in: window)?.outlineView {
            for row in 0..<list.numberOfRows {
                let rect = list.rect(ofRow: row)
                let pt = list.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
                if let event = NSEvent.mouseEvent(with: .mouseMoved, location: pt, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 0, pressure: 0) { window.sendEvent(event) }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        check((RenderProbe.counts["TabRowView"] ?? 0) == 0, "hovering full sidebar rows does not re-evaluate TabRowView or favicons")
        for t in hoverTabs { state.closeTab(t.id, removingPin: true) }

        print("IKTEST sidebarinteractionchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}

@MainActor
private final class AddressClickProbe: NSView {
    var clicks = 0
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { clicks += 1 }
    override func mouseUp(with event: NSEvent) {}
}
#endif
