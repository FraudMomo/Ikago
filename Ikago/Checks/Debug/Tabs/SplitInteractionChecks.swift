#if DEBUG
import AppKit

@MainActor
enum SplitInteractionChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST splitinteraction \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let root = FileManager.default.temporaryDirectory.appending(path: "IkagoSplitChecks-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        for edge in [SplitEdge.left, .right, .top, .bottom] {
            let store = SessionStore(directory: root.appending(path: UUID().uuidString))
            let state = BrowserState(store: store)
            let a = state.newTab(url: "https://a.example")!
            let b = state.newTab(url: "https://b.example", select: false)!
            state.splitWithDropped(a.id, edge: edge)
            let group = state.splitGroup(of: a.id) ?? []
            let empty = group.first { state.tab($0)?.url == InternalPage.splitEmpty.url }
            check(group.count == 2 && empty != nil && state.activeTabID == a.id, "active tab opens empty split on \(edge)")
            check(edge.isLeading ? group.first == a.id : group.last == a.id, "dragged active tab occupies requested side")
            check(state.splitLayout == (edge.isHorizontalAxis ? .columns : .rows), "drop chooses matching axis")
            state.saveNow()
            let restored = BrowserState(store: store)
            // Session validation covers the internal placeholder URL and split membership.
            do { try state.snapshot().validate(); check(true, "empty split is a valid session") }
            catch { check(false, "empty split session validation") }
            check(restored.splits == state.splits && restored.tabs.map(\.saved) == state.tabs.map(\.saved), "empty split restores")
            if let empty {
                state.fillEmptySplit(empty, with: b.id)
                check(state.splitGroup(of: b.id) == group.map { $0 == empty ? b.id : $0 } && state.tab(empty) == nil,
                      "drop fills exact empty slot without changing layout")
            }
            state.separate(b.id)
            check(state.splits.isEmpty && state.tab(b.id) != nil, "removing pane keeps tab open")
        }
        let capacity = BrowserState(store: SessionStore(directory: root.appending(path: "capacity")))
        let members = (0..<6).map { capacity.newTab(url: "https://pane\($0).example")!.id }
        capacity.splits = [Array(members.prefix(4)), Array(members.suffix(2))]
        capacity.select(members[0])
        let before = capacity.splits
        capacity.splitWithDropped(members[4], edge: .right)
        check(capacity.splits == before, "full target does not dismantle source group")
        let state = browser.state
        let originalIDs = Set(state.tabs.map(\.id)), active = state.activeTabID
        let topTabs = state.browserPreferences.sidebarTopTabs, splitLayout = state.splitLayout
        defer {
            for tab in state.tabs where !originalIDs.contains(tab.id) { state.closeTab(tab.id, removingPin: true) }
            state.browserPreferences.sidebarTopTabs = topTabs; state.splitLayout = splitLayout
            if let active { state.select(active) }
        }
        browser.palette.onDismiss()
        for mode in ["sidebar", "tabs"] {
            state.browserPreferences.sidebarTopTabs = mode == "tabs" ? true : nil
            let a = state.newTab(url: InternalPage.history.url)!, b = state.newTab(url: InternalPage.bookmarks.url, select: false)!
            let provider = TabDrag.provider(b.id)
            browser.chrome.beginTabDrag(b.id)
            browser.chrome.endTabDrag()
            await withCheckedContinuation { continuation in
                TabDrag.load(provider, into: nil) { id in
                    state.splitWithDropped(id, edge: .right)
                    continuation.resume()
                }
            }
            check(state.splitGroup(of: a.id)?.contains(b.id) == true, "\(mode) drop survives cleared drag UI state")
            try? await Task.sleep(for: .milliseconds(250))
            if let controller = browser.content.controller(for: b.id) {
                controller.setHeaderVisible(true)
                controller.header?.layoutSubtreeIfNeeded()
                check(controller.header?.closeButton.superview === controller.header && controller.header?.handle.superview === controller.header,
                      "native close button and drag handle are separate hit targets")
                if let header = controller.header {
                    let point = header.closeButton.convert(NSPoint(x: 13, y: 11), to: controller.hostView.superview)
                    let hit = controller.hostView.hitTest(point)
                    check(hit === header.closeButton || hit?.isDescendant(of: header.closeButton) == true, "header close button receives actual pane hit testing")
                }
                controller.header?.closeButton.performClick(nil)
                check(state.splitGroup(of: b.id) == nil && state.tab(b.id) != nil, "\(mode) actual header button removes pane and retains tab")
            } else { check(false, "pane controller exists") }
            state.closeTab(a.id, removingPin: true); state.closeTab(b.id, removingPin: true)
        }
        failures += await NativeSplitDropChecks.run(browser)
        failures += await runRailSplitChecks(browser)
        print("IKTEST splitinteractionchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }

    private static func runRailSplitChecks(_ browser: BrowserWindowController) async -> Int {
        let state = browser.state, original = state.snapshot()
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST splitinteraction \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        defer { state.apply(original) }
        guard let window = browser.window else { return 1 }
        window.makeKeyAndOrderFront(nil)
        state.browserPreferences.sidebarTopTabs = nil
        state.sidebarVisible = true
        state.browserPreferences.sidebarCompact = true
        state.browserPreferences.railHoverEffect = .magnify
        let a = state.newTab(url: InternalPage.history.url)!
        let b = state.newTab(url: InternalPage.bookmarks.url, select: false)!
        let extra = state.newTab(url: InternalPage.downloads.url, select: false)!
        state.splitActive(with: b.id)
        state.select(a.id)
        try? await Task.sleep(for: .milliseconds(500))
        guard let controller = SidebarOutlineController.shown(in: window), controller.rail != nil else {
            check(false, "rail outline controller is shown")
            return failures
        }
        let outline = controller.outlineView
        let splitRow = (0..<outline.numberOfRows).first {
            guard let node = outline.item(atRow: $0) as? OutlineNode, case .tabs(let ids) = node.row.kind else { return false }
            return ids == [a.id, b.id]
        }
        check(splitRow != nil, "rail lists split pair as one row")
        if let splitRow {
            let cellRect = outline.frameOfCell(atColumn: 0, row: splitRow)
            check(abs(cellRect.height - SidebarRail.splitRowHeight(count: 2)) < 0.5, "rail split row height fits both linked tiles")
            outline.onClick?(splitRow, SidebarRail.splitTileHeight + SidebarRail.splitTileGap + 18)
            check(state.activeTabID == b.id, "clicking second tile in rail split focuses second pane")
            outline.onClick?(splitRow, 18)
            check(state.activeTabID == a.id, "clicking first tile in rail split focuses first pane")
            outline.onClick?(splitRow, SidebarRail.splitTileHeight + SidebarRail.splitTileGap + 18)
            check(state.activeTabID == b.id, "clicking second tile again focuses second pane")
        }
        // Magnify registers both split tabs separately so hovering each tile opens its own island.
        let model = browser.chrome.rail
        if let surface = model.surface, let railRect = surface.windowRect {
            model.startForCheck(rail: surface, effect: .magnify)
            let tileA = LayoutChecks.frames["rail-tab-\(a.id)"]
            let tileB = LayoutChecks.frames["rail-tab-\(b.id)"]
            check(tileA != nil && tileB != nil, "both split tiles report their layout frames in the rail")
            let height = window.contentView?.bounds.height ?? railRect.height
            if let tileA, let tileB {
                model.pretendPointer = .some(NSPoint(x: railRect.midX, y: height - tileA.midY))
                model.tick(); model.tick()
                check(model.hovered?.key.kind == .tab(a.id), "Magnify selects first split pane when hovering top tile")
                model.pretendPointer = .some(NSPoint(x: railRect.midX, y: height - tileB.midY))
                model.tick()
                check(model.hovered?.key.kind == .tab(b.id), "Magnify selects second split pane when hovering bottom tile")
            }
            model.pretendPointer = nil
            model.reset()
        } else {
            check(false, "rail hover surface is present")
        }
        state.select(extra.id)
        try? await Task.sleep(for: .milliseconds(150))
        check(state.activeTabID == extra.id, "selecting another tab leaves split pair intact in rail")
        return failures
    }
}
#endif
