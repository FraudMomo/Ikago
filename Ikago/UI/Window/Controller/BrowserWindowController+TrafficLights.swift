import AppKit

extension BrowserWindowController {
    /// Collapsed sidebar: no traffic lights over the page until the sidebar peeks in (or the Top Tabs row holds
    /// them). Full screen: only with the revealed sidebar.
    var showsTrafficLights: Bool {
        if state.webApp != nil { return !state.isImmersive }
        if state.isImmersive { return chrome.peeking || state.sidebarVisible }
        return state.sidebarVisible || chrome.peeking || state.showsSidebarTopTabs
    }

    /// The icon rail stacks the lights in a column, which the titlebar has no room for.
    /// Not under the Top Tabs row, which holds the lights itself.
    private var railLights: Bool {
        state.webApp == nil && state.showsSidebarRail && !state.showsSidebarTopTabs
    }

    /// The system's buttons in a window; Ikago's own (`FullScreenWindowControls`) in full screen and on the
    /// rail. Convert both axes through the content view: a standard button's titlebar container has its own
    /// origin, which must not be added to the intended window coordinates.
    /// `glide`: the sidebar changed, so lights that come, go or move follow its panel (`TrafficLightsMotion`). Other
    /// calls (a resize, a dragged sidebar width) only place them.
    func positionTrafficLights(glide: Bool = false) {
        guard let window, let content = window.contentView else { return }
        let drawn = window.isInFullScreen || railLights
        let showing = showsTrafficLights || railLights
        var change = TrafficLightsMotion.Change.none
        // Read before `update`, which notes whether full screen changed.
        let form = lightsMotion.form(rail: railLights, docked: state.sidebarVisible && !state.usesTabsLayout && state.webApp == nil,
                                     immersive: state.isImmersive)
        if glide { change = lightsMotion.update(visible: showing, immersive: state.isImmersive, panel: lightsPanel) }
        else if showing { lightsMotion.remember(lightsPanel) }
        // From whichever placement sees it first: Show Full Sidebar also ends Expand, whose own placement (no `glide`)
        // can come first, and the change it noted was gone by the sidebar's (the lights popped into the row).
        let changesForm = change == .none && !window.isInFullScreen ? form : .none
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        for button in buttons { button.isHidden = drawn }
        if drawn {
            lightsMotion.cancelLeave()
            // Hidden under Ikago's own, so they come back from nothing.
            for button in buttons { button.alphaValue = 0 }
            fullScreenControls.show(above: background.shell)
            let band = browserWindow?.fullScreenTopBand ?? 0
            // Full screen: below what the band leaves of the menu bar, so the menu bar never covers them; no margins.
            let lower = state.immersiveChromeTop
            let inset = state.isImmersive ? 0 : CGFloat(state.frameInset)
            let shift: CGPoint
            if railLights {
                // A column in the rail; a row in the top row of Expand's full sidebar while it is out over the rail, as
                // when the sidebar is docked. The lights glide between the two with the panel.
                let columnX = inset + (BrowserState.sidebarRailWidth - 14) / 2
                shift = fullScreenControls.placeRail(column: (columnX, max(inset, 8) + 16 + lower),
                                                     row: (19, state.sidebarRowCenter + lower),
                                                     band: band, expanded: chrome.rail.expanded, fromRow: changesForm == .toColumn)
                chrome.rail.lightsMoves += 1
            } else {
                // The sidebar's top row: docked from the top edge, or peeking inside its margin.
                let frame = CGFloat(state.frameInset)
                let panel: CGFloat = state.sidebarVisible ? 0 : max(frame, 6)
                shift = fullScreenControls.place(firstX: state.sidebarVisible ? 19 : panel + 15,
                                                 centerFromTop: panel + max(0, 8 - frame) + 18 + lower, band: band)
            }
            if let host = fullScreenControls.hostView { follow(host, change, shift: shift, showing: showing, glide: glide, hides: true) }
            return
        }
        // Both axes, every time: AppKit never moves the buttons back by itself, so setting only one kept whatever
        // the other had been left at (the lights jumped between layouts).
        let center: CGFloat
        let x: CGFloat
        if state.webApp != nil {
            center = 19; x = 19 + CGFloat(state.frameInset)
        } else if state.showsSidebarTopTabs {
            // At the start of the tab row.
            center = state.sidebarRowCenter; x = 19
        } else if state.sidebarVisible {
            center = state.sidebarRowCenter; x = 19
        } else {
            // Revealed over the page: inside the floating card's margin.
            let frame = CGFloat(state.frameInset)
            center = max(frame, 6) + max(0, 8 - frame) + BrowserState.sidebarRowHeight / 2
            x = max(frame, 6) + 13
        }
        let centerY = content.isFlipped ? content.bounds.minY + center : content.bounds.maxY - center
        // Ikago's own lights on the rail leave with it, then go; the system's are not shown meanwhile.
        let railLeaves = change == .leaves && fullScreenControls.isShown
        if railLeaves, let host = fullScreenControls.hostView {
            let token = lightsMotion.beginLeave()
            lightsMotion.animate(host, change: .leaves, shift: .zero) { [weak self] in
                MainActor.assumeIsolated { if self?.lightsMotion.endLeave(token) == true { self?.fullScreenControls.hide() } }
            }
        } else if changesForm == .toRow, fullScreenControls.isShown {
            // The rail became the full sidebar: its lights glide from the column into the row, then the system's, in the
            // same place, take over.
            let token = lightsMotion.beginLeave()
            fullScreenControls.glideToRow { [weak self] in
                guard let self, lightsMotion.endLeave(token) else { return }
                fullScreenControls.hide()
                positionTrafficLights()
            }
        } else {
            if change != .none { lightsMotion.cancelLeave() }
            if !lightsMotion.isLeaving { fullScreenControls.hide() }
        }
        for (index, button) in buttons.enumerated() {
            guard let parent = button.superview else { continue }
            let point = parent.convert(NSPoint(x: x + CGFloat(index) * 23, y: centerY), from: content)
            let origin = NSPoint(x: point.x.rounded(), y: (point.y - button.frame.height / 2).rounded())
            let old = button.frame.origin
            if old != origin { button.setFrameOrigin(origin) }
            // Not while Ikago's own are still on screen, gliding or leaving.
            if railLeaves || (lightsMotion.isLeaving && fullScreenControls.isShown) { button.alphaValue = 0 }
            else { follow(button, change, shift: CGPoint(x: old.x - origin.x, y: old.y - origin.y), showing: showing, glide: glide, hides: false) }
        }
    }

    /// A light, or Ikago's own host of them, that comes, goes or moves with the sidebar takes the panel's spring; one
    /// that doesn't is simply shown or not (and is hidden for good when it is Ikago's and gone).
    private func follow(_ view: NSView, _ change: TrafficLightsMotion.Change, shift: CGPoint, showing: Bool, glide: Bool, hides: Bool) {
        switch change {
        case .arrives:
            view.isHidden = false
            lightsMotion.animate(view, change: .arrives, shift: shift)
        case .leaves:
            lightsMotion.animate(view, change: .leaves, shift: shift) { [weak self, weak view] in
                MainActor.assumeIsolated { if hides, self?.showsTrafficLights == false { view?.isHidden = true } }
            }
        case .none:
            if glide, showing, shift != .zero { lightsMotion.animate(view, change: .arrives, shift: shift) }
            else if !lightsMotion.isMoving(view) {
                view.alphaValue = showing ? 1 : 0
                if hides { view.isHidden = !showing }
            }
        }
    }

    /// The panel the lights travel with: how far it goes to leave the window, and for how long. The docked sidebar slides
    /// on `SidebarSlide`, the peeking one on its own spring (`BrowserRootView.revealAnimation`).
    private var lightsPanel: TrafficLightsMotion.Panel {
        let frame = CGFloat(state.frameInset)
        if state.sidebarVisible {
            let width = state.showsSidebarRail ? BrowserState.sidebarRailWidth : state.sidebarWidth
            return .init(travel: width + (state.isImmersive ? 0 : frame), arrives: SidebarSlide.duration, leaves: SidebarSlide.duration)
        }
        let width = state.usesTabsLayout ? BrowserState.sidebarRailWidth : state.sidebarWidth
        return .init(travel: width + 2 * max(frame, 6), arrives: 0.22, leaves: 0.16)
    }
}
