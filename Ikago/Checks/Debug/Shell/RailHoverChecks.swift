#if DEBUG
import AppKit

/// A quick local check that the icon sidebar's hover effects (`RailHoverModel`) haven't broken badly: every run ends
/// back at `idle` once the pointer leaves, in every sidebar style, including a rail slid in from the window's edge
/// under Top Tabs. A pretend pointer drives the state machine; the real one is never moved. How it looks and feels is
/// for a person to judge.
@MainActor
enum RailHoverChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST railhover \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        var preferences = BrowserPreferences()
        preferences.railHoverEffect = .widen
        let encoded = try? JSONEncoder().encode(preferences)
        let fields = encoded.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let decoded = encoded.flatMap { try? JSONDecoder().decode(BrowserPreferences.self, from: $0) }
        check(fields?["railHover"] as? String == "expand" && decoded?.railHoverEffect == .widen,
              "Show Names saves an Expand fallback for older Ikago versions")
        let state = browser.state, chrome = browser.chrome, model = chrome.rail
        let prefs = state.browserPreferences
        let saved = (prefs.railHoverEffect, prefs.sidebarCompact, state.sidebarVisible, prefs.sidebarTopTabs, prefs.sidebarEdgePeek)
        // A Space of its own, so every tile is on screen whatever earlier checks left: the list only makes the rows it
        // shows, and only those register.
        let home = state.activeSpaceID
        let space = state.createSpace(name: "Rail Checks", symbol: "circle", isolated: false)
        state.switchSpace(space.id)
        defer { state.switchSpace(home); state.deleteSpace(space.id) }
        LayoutSwitch.set(tabs: false, state: state)
        state.browserPreferences.sidebarCompact = true
        state.sidebarVisible = true
        var made: [String] = []
        for index in 0..<4 { if let tab = state.newTab(url: "about:blank#rail\(index)", select: false) { made.append(tab.id) } }
        defer { model.pretendPointer = nil }

        /// Puts the pretend pointer in the middle of the rail (and starts the machine, as the rail's tracking view
        /// would), or off the window.
        func point(onRail: Bool, effect: RailHoverEffect, fromTop: CGFloat? = nil) {
            guard onRail, let surface = model.surface, let rect = surface.windowRect else {
                model.pretendPointer = .some(nil)
                return
            }
            model.pretendPointer = .some(NSPoint(x: rect.midX, y: fromTop.map { rect.maxY - $0 } ?? rect.midY))
            model.startForCheck(rail: surface, effect: effect)
        }
        let settled = Duration.milliseconds(900)

        // Magnify: open on the rail with a row for the tile under the pointer; idle once it leaves.
        state.browserPreferences.railHoverEffect = nil
        try? await Task.sleep(for: .milliseconds(600))
        state.browserPreferences.railHoverEffect = .magnify
        try? await Task.sleep(for: .milliseconds(900))
        check(model.surface?.windowRect != nil, "the rail is followed")
        // Turned on while the rail is showing, Magnify reaches every icon, not only the essentials: the list's tiles,
        // New Tab and the groups too.
        let growable = model.registeredForCheck
        check(made.allSatisfy { id in growable.contains(.tab(id)) } && growable.contains(.newTab),
              "Magnify turned on in the rail grows the list's tabs and New Tab")
        // Toolbar placement can move the first tile down. Aim at the tile the list actually drew.
        let railTop = model.surface?.windowRect?.maxY ?? 0
        let top = railTop - (model.growableTilesForCheck.first?.tile.midY ?? railTop)
        point(onRail: true, effect: .magnify, fromTop: top)
        try? await Task.sleep(for: .milliseconds(400))
        let pointerY = (model.surface?.windowRect?.maxY ?? 0) - top
        check(model.phase == .open && model.strength == 1 && model.rowOnScreen
              && !model.isFastPollingForCheck
              && model.hovered.map { abs($0.tile.midY - pointerY) <= 24 } == true,
              "on the rail, Magnify opens without 60 Hz polling and shows a row for the tile under the pointer")
        let first = (model.hovered, model.neighbours)
        check(!first.1.isEmpty && first.1.allSatisfy { $0.key != first.0?.key }, "the tiles beside it are its neighbours")
        // Moving within the tile changes nothing; moving to the next tile moves the carousel.
        point(onRail: true, effect: .magnify, fromTop: top + 8)
        try? await Task.sleep(for: .milliseconds(150))
        let still = model.hovered == first.0 && model.neighbours == first.1
        point(onRail: true, effect: .magnify, fromTop: top + 50)
        try? await Task.sleep(for: .milliseconds(150))
        check(still && model.hovered != first.0 && model.hovered?.key == first.1.last?.key,
              "the carousel stays put within a tile and moves to the next tile")
        point(onRail: false, effect: .magnify)
        try? await Task.sleep(for: settled)
        check(model.phase == .idle && model.strength == 0 && model.hovered == nil && model.neighbours.isEmpty && !model.overlayOnScreen,
              "off the rail, Magnify goes back to idle")
        // An open group's tabs: each is growable, and the pointer walking down the rail meets every tile in turn, none skipped.
        let group = state.createFolder(named: "Walk")
        var grouped: [String] = []
        for index in 0..<4 {
            if let tab = state.newTab(url: "about:blank#walk\(index)", select: false, folderID: group.id) { grouped.append(tab.id) }
        }
        if !group.isOpen { state.toggleFolder(group.id) }
        try? await Task.sleep(for: .milliseconds(900))
        let tiles = model.growableTilesForCheck
        let registered = model.registeredForCheck
        check(grouped.allSatisfy { registered.contains(.tab($0)) } && registered.contains(.folder(group.id)),
              "an open group's icon and its tabs are all growable")
        var met: [RailItemKind] = []
        if let rect = model.surface?.windowRect, let surface = model.surface {
            for tile in tiles {
                model.pretendPointer = .some(NSPoint(x: rect.midX, y: tile.tile.midY))
                model.startForCheck(rail: surface, effect: .magnify)
                try? await Task.sleep(for: .milliseconds(120))
                if let kind = model.hovered?.key.kind { met.append(kind) }
            }
        }
        check(met == tiles.map(\.kind), "walking down the rail, Magnify meets every tile in turn")
        point(onRail: false, effect: .magnify)
        for id in grouped { state.closeTab(id) }
        try? await Task.sleep(for: settled)
        // A drag that starts on the carousel's tiles: Magnify steps aside at once, but its copy of the rail (whose list is
        // the drag's source) stays mounted until the drag is over, then goes.
        point(onRail: true, effect: .magnify, fromTop: top + 50)
        try? await Task.sleep(for: .milliseconds(400))
        if model.phase == .open, let id = made.first {
            chrome.draggingTabID = id
            model.tick()
            let stepsAside = model.phase == .idle && model.passingThrough == true && model.anchor != nil
            point(onRail: false, effect: .magnify)
            try? await Task.sleep(for: .milliseconds(150))
            let kept = model.anchor != nil
            chrome.draggingTabID = nil
            model.tick()
            check(stepsAside && kept && model.anchor == nil, "a drag from Magnify's tiles keeps its list until the drag ends")
        } else {
            check(false, "Magnify opens before a drag")
        }
        point(onRail: false, effect: .magnify)
        try? await Task.sleep(for: settled)
        check(RailHover.scale(.hovered, strength: 1) > RailHover.scale(.neighbour, strength: 1) && RailHover.scale(.neighbour, strength: 1) > 1
              && RailHover.scale(nil, strength: 1) == 1, "the hovered icon grows most, its neighbours a little, others not at all")
        check(RailHover.largest <= 1.2 && RailHover.nameSize == 13, "the icon grows subtly and names stay at the sidebar's size")
        // Frost follows the growth: most on the hovered island, less on a neighbour's, none at rest. The island is as tall
        // as its icon grown plus the same room all round.
        check(RailHover.frost(scale: RailHover.largest) == 1 && RailHover.frost(scale: RailHover.neighbour) < 1
              && RailHover.frost(scale: RailHover.neighbour) > 0 && RailHover.frost(scale: 1) == 0, "frost is strongest on the hovered island")
        check(RailHover.islandHeight(iconSize: 16, scale: RailHover.largest) >= 36 && RailHover.islandHeight(iconSize: 30, scale: RailHover.largest) == 30 * RailHover.largest + 2 * RailHover.islandInset,
              "the island covers its tile, and a large icon with equal room")

        // Magnify never stays open for the window's other controls (an address in use, the downloads list): its islands
        // go with the pointer. (Expand's sidebar holds still for them, and that is its own business.)
        state.browserPreferences.railHoverEffect = .magnify
        try? await Task.sleep(for: .milliseconds(400))
        chrome.showDownloads = true
        point(onRail: true, effect: .magnify, fromTop: top + 50)
        try? await Task.sleep(for: .milliseconds(300))
        let opened = model.phase == .open && model.hovered != nil
        point(onRail: false, effect: .magnify)
        try? await Task.sleep(for: settled)
        chrome.showDownloads = false
        check(opened && model.phase == .idle && model.hovered == nil && model.neighbours.isEmpty && model.hoveredButton == nil,
              "Magnify clears when the pointer leaves, even with the downloads list open")
        // The app going to the background (no pointer on this window) clears it too.
        point(onRail: true, effect: .magnify, fromTop: top + 50)
        try? await Task.sleep(for: .milliseconds(300))
        let again = model.phase == .open
        model.pretendPointer = .some(nil)
        try? await Task.sleep(for: settled)
        check(again && model.phase == .idle && model.hovered == nil && !model.overlayOnScreen, "Magnify clears when the pointer is gone from the window")

        // Both wide sidebars sit in the key window. The page's AppKit viewport follows their edge while keeping
        // the page's window position and size fixed. Check hit testing at points on both sides of that edge.
        if let window = browser.window, let root = window.contentView {
            let page = browser.content.view
            func hitsPage(_ point: NSPoint) -> Bool {
                var hit = root.hitTest(root.convert(point, from: nil))
                while let view = hit, view !== page { hit = view.superview }
                return hit === page
            }

            for effect in [RailHoverEffect.widen, .expand] {
                state.browserPreferences.railHoverEffect = effect
                try? await Task.sleep(for: .milliseconds(400))
                let pageFrame = page.convert(page.bounds, to: nil)
                let covered = NSPoint(x: pageFrame.minX + 30, y: pageFrame.midY)
                let exposed = NSPoint(x: pageFrame.midX, y: pageFrame.midY)
                check(hitsPage(covered), "\(effect) starts with the page available under the sidebar's future position")
                point(onRail: true, effect: effect)
                try? await Task.sleep(for: settled)
                let outlineInBrowser = SidebarOutlineController.made.allObjects.contains {
                    $0.outlineView.window === window && (effect == .widen ? $0.rail?.namedWidth != nil : $0.rail == nil)
                }
                check(model.expanded && outlineInBrowser, "\(effect) renders in the browser window for active glass")
                // Magnify ran first, so its overlay window is in place: it must let the clicks through to the sidebar.
                check(browser.railOverlay?.takesPointer == false, "\(effect) leaves Magnify's window letting clicks through")
                // Nor may it keep tabs' cards away: none of this window's own windows over the wide sidebar takes the
                // pointer there (`tabHoverBlocked(at:)` passes over the see-through ones). Other apps' windows can lie over
                // a check run in the background, so the stacking itself isn't asked.
                if let panel = model.widePanelFrame {
                    let row = window.convertPoint(toScreen: NSPoint(x: panel.minX + 60, y: panel.midY))
                    let over = (window.childWindows ?? []).filter { $0.isVisible && $0.frame.contains(row) }
                    check(over.allSatisfy { $0.ignoresMouseEvents || $0.alphaValue == 0 },
                          "\(effect) lets a tab's hover card show over the wide sidebar")
                }
                let trackingEdge = page.superview.map { $0.convert($0.bounds, to: nil).minX }
                check(!hitsPage(covered) && hitsPage(exposed) && trackingEdge == model.widePanelFrame?.maxX,
                      "\(effect) limits the page's input region to the area beside the sidebar")
                check(page.convert(page.bounds, to: nil) == pageFrame, "\(effect) keeps the page's size and position")
                if let controls = browser.railControls.hostView,
                   let light = browser.railControls.lightRects(in: window).first {
                    var hit = root.hitTest(root.convert(NSPoint(x: light.midX, y: light.midY), from: nil))
                    while let view = hit, view !== controls { hit = view.superview }
                    check(hit === controls, "\(effect) leaves the traffic lights above the sidebar")
                }
                point(onRail: false, effect: effect)
                try? await Task.sleep(for: settled)
                check(model.phase == .idle && !model.covered && hitsPage(covered),
                      "\(effect) restores the page's input region when it closes")
            }
        }

        // Expand: out on the rail, always back to idle once the pointer leaves.
        state.browserPreferences.railHoverEffect = .expand
        try? await Task.sleep(for: .milliseconds(400))
        var back = true
        for _ in 0..<3 {
            point(onRail: true, effect: .expand)
            try? await Task.sleep(for: .milliseconds(300))
            let out = model.expanded && model.covered
            point(onRail: false, effect: .expand)
            try? await Task.sleep(for: settled)
            back = back && out && model.phase == .idle && !model.covered && !model.overlayOnScreen
        }
        check(back, "Expand widens on the rail and goes back to idle every time the pointer leaves")

        point(onRail: true, effect: .expand)
        try? await Task.sleep(for: .milliseconds(300))
        // A tab dragged out of Expand's sidebar over the page: the effect stays out, but the overlay lets the drag through
        // to the browser window (split view's targets); back over the sidebar it takes it again.
        if let rail = model.surface?.windowRect, let window = browser.window, let id = made.first {
            chrome.draggingTabID = id
            model.pretendPointer = .some(NSPoint(x: window.frame.width * 0.7, y: rail.midY))
            try? await Task.sleep(for: .milliseconds(150))
            let overPage = model.passingThrough == true && model.expanded
            model.pretendPointer = .some(NSPoint(x: rail.minX + 120, y: rail.midY))
            try? await Task.sleep(for: .milliseconds(150))
            let overSidebar = model.passingThrough == false
            chrome.draggingTabID = nil
            check(overPage && overSidebar, "a drag over the page passes through the overlay; over Expand's sidebar it doesn't")
        }
        point(onRail: false, effect: .expand)
        try? await Task.sleep(for: settled)
        check(model.anchor == nil, "back at idle the overlay holds nothing")

        // Expand opens from anywhere on the rail, its buttons too (the full sidebar it brings has the same controls).
        if let toggle = LayoutChecks.frames["rail-sidebar-toggle"], let content = browser.window?.contentView {
            model.pretendPointer = .some(content.convert(NSPoint(x: toggle.midX, y: content.isFlipped ? toggle.midY : content.bounds.height - toggle.midY), to: nil))
            if let surface = model.surface { model.startForCheck(rail: surface, effect: .expand) }
            try? await Task.sleep(for: .milliseconds(400))
            check(model.expanded && model.passingThrough == false, "over the rail's sidebar button Expand opens and takes the pointer")
            point(onRail: false, effect: .expand)
            try? await Task.sleep(for: settled)
            // The button keeps the full sidebar. With Expand closed but its effect still set, ending the effect places the
            // lights on its own before the sidebar does; they still glide from the rail's column into the row before the
            // system's take over, instead of popping there.
            browser.showFullSidebar()
            try? await Task.sleep(for: .milliseconds(60))
            let system = browser.window?.standardWindowButton(.closeButton)
            check(browser.railControls.isShown && system?.alphaValue == 0, "Show Full Sidebar from the rail: its lights glide into the row")
            try? await Task.sleep(for: .milliseconds(600))
            check(!browser.railControls.isShown && system?.alphaValue == 1 && system?.isHidden == false,
                  "and the system's lights take over there")
            state.browserPreferences.sidebarCompact = true
            try? await Task.sleep(for: .milliseconds(600))
        }

        // The rail's own buttons (the sidebar button at the top, Tab Groups at the foot) take real clicks under Magnify:
        // the overlay window lies over them, and the window server gives it the click unless it lets the pointer through.
        // (Expand covers them with the full sidebar, which has the same controls.) A hidden group puts Tab Groups in the
        // foot.
        let hiddenGroup = state.createFolder(named: "Rail Hidden", with: made.last)
        _ = state.hideFolder(hiddenGroup.id)
        try? await Task.sleep(for: .milliseconds(500))
        let buttonNames = ["rail-sidebar-toggle", "rail-foot-tabGroups"]
        if let content = browser.window?.contentView {
            for effect in [RailHoverEffect.magnify] {
                state.browserPreferences.railHoverEffect = effect
                try? await Task.sleep(for: .milliseconds(400))
                for name in buttonNames {
                    guard let frame = LayoutChecks.frames[name] else { check(false, "the rail shows \(name)"); continue }
                    point(onRail: true, effect: effect)
                    try? await Task.sleep(for: .milliseconds(150))
                    let open = model.shown
                    model.pretendPointer = .some(content.convert(NSPoint(x: frame.midX, y: content.isFlipped ? frame.midY : content.bounds.height - frame.midY), to: nil))
                    try? await Task.sleep(for: .milliseconds(100))
                    check(open && model.passingThrough == true, "\(effect): over \(name) the overlay lets the click through")
                    // The button under the pointer grows (read from the pointer, never the button's own hover), and nothing
                    // stays grown once the pointer is gone.
                    let grown = model.hoveredButton != nil
                    point(onRail: false, effect: effect)
                    try? await Task.sleep(for: settled)
                    check(grown && model.hoveredButton == nil, "\(effect): \(name) grows under the pointer and is back at rest after it")
                }
            }
        }
        state.deleteFolder(hiddenGroup.id)

        // After switching sidebar styles back and forth, the effects open on the rail that is there and go back.
        var follows = true
        for (compact, visible) in [(false, true), (true, true), (true, false), (true, true), (false, true), (true, true)] {
            state.browserPreferences.sidebarCompact = compact ? true : nil
            state.sidebarVisible = visible
            try? await Task.sleep(for: .milliseconds(700))
            if !(compact && visible) {
                follows = follows && model.phase == .idle && !model.overlayOnScreen
                continue
            }
            follows = follows && model.surface?.isOnScreen == true
            point(onRail: true, effect: .expand)
            try? await Task.sleep(for: .milliseconds(300))
            follows = follows && model.expanded
            point(onRail: false, effect: .expand)
            try? await Task.sleep(for: settled)
            follows = follows && model.phase == .idle
        }
        check(follows, "after switching sidebar styles, the effects follow the rail on screen and go back")

        // Switching the sidebar away while the wider rail is out leaves nothing behind.
        point(onRail: true, effect: .expand)
        try? await Task.sleep(for: .milliseconds(300))
        let wasOut = model.expanded
        state.sidebarVisible = false
        try? await Task.sleep(for: .milliseconds(500))
        check(wasOut && model.phase == .idle && !model.overlayOnScreen, "hiding the sidebar while Expand is out takes it away")
        model.pretendPointer = .some(nil)

        // Top Tabs, sidebar hidden, the rail slid in from the edge: Expand opens on it, goes back, and the rail slides away.
        LayoutSwitch.set(tabs: true, state: state)
        state.browserPreferences.sidebarEdgePeek = true
        state.sidebarVisible = false
        try? await Task.sleep(for: .milliseconds(600))
        chrome.peek()
        try? await Task.sleep(for: .milliseconds(700))
        point(onRail: true, effect: .expand)
        try? await Task.sleep(for: .milliseconds(400))
        let peekOut = model.expanded
        chrome.peekHovered = false
        point(onRail: false, effect: .expand)
        try? await Task.sleep(for: .milliseconds(1400))
        check(peekOut && model.phase == .idle && !model.overlayOnScreen && !chrome.peeking,
              "Top Tabs: Expand on the slid-in rail goes back and the rail slides away")

        // The rail's line hides its pinned tabs: the pinned one in use moves off, choosing a pinned tab brings them back,
        // and a session saved before the setting restores with them shown.
        LayoutSwitch.set(tabs: false, state: state)
        if made.count >= 2 {
            state.togglePin(made[0])
            state.select(made[0])
            state.setRailPinsHidden(true)
            let hidden = state.hidesRailPins && state.activeTab?.pinned == false
            state.select(made[0])
            check(hidden && !state.hidesRailPins, "hiding pinned tabs in the rail moves off one, and choosing one shows them again")
            state.setRailPinsHidden(true)
            let encoded = (try? JSONEncoder().encode(state.activeSpace)).flatMap { try? JSONDecoder().decode(SpaceProfile.self, from: $0) }
            check(encoded?.railHidesPins == true, "hidden pinned tabs are saved with the Space")
            state.setRailPinsHidden(false)
            check(state.activeSpace.railHidesPins == nil, "shown again, the Space keeps no setting")
            state.togglePin(made[0])
        }

        for id in made { state.closeTab(id) }
        LayoutSwitch.set(tabs: saved.3 == true, state: state)
        state.browserPreferences.railHoverEffect = saved.0
        state.browserPreferences.sidebarCompact = saved.1
        state.sidebarVisible = saved.2
        state.browserPreferences.sidebarEdgePeek = saved.4
        print("IKTEST railhoverchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
