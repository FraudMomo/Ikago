#if DEBUG
import AppKit

/// The page's top edge (`PageWindowGrab`): with the address in the sidebar, a thin line along the window's top edge
/// (`band`, measured from that edge; the margin above the page counts in it) is the window's and below it the
/// page's; a double-click on it zooms the window; Top Tabs leaves every click to the page. With the address bar above
/// the page the page moves nothing, the bar does: its field at rest drags the window past a few points and opens the
/// address on a plain click, while the buttons beside it keep their own clicks. In both, macOS itself moves the window
/// from nowhere under the titlebar.
@MainActor
enum PageGrabChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST pagegrab \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let state = browser.state
        // The Sidebar layout, whatever an earlier check left: Top Tabs' page has no margin above it to drag by.
        state.browserPreferences.sidebarTopTabs = nil
        try? await Task.sleep(for: .milliseconds(300))
        let dock = state.sidebarVisible ? CGFloat(state.sidebarWidth) : 0
        defer { print("IKTEST pagegrabchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)") }
        browser.open(base + "/login.html", inNewTab: true)
        for _ in 0..<250 where state.activeTab?.isLoading != false { try? await Task.sleep(for: .milliseconds(20)) }
        try? await Task.sleep(for: .milliseconds(300))
        guard let grab = browser.pageWindowGrab, let window = browser.window else { return check(false, "the page grab is running") }
        let content = browser.content.view
        func event(_ type: NSEvent.EventType, y: CGFloat, clicks: Int = 1) -> NSEvent {
            let point = CGPoint(x: content.bounds.midX, y: content.isFlipped ? y : content.bounds.height - y)
            return NSEvent.mouseEvent(with: type, location: content.convert(point, to: nil), modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                      context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
        }

        // Measured from the window's top edge: what moves the window there is the margin above the page (a drag area) and
        // the page's own edge.
        let band = grab.band
        check(band <= 15, "the band is a thin line (\(band) pt)")
        func fromTop(_ distance: CGFloat) -> NSEvent {
            let point = NSPoint(x: content.convert(NSPoint(x: content.bounds.midX, y: 0), to: nil).x, y: window.frame.height - distance)
            return NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func movesWindow(_ distance: CGFloat) -> Bool {
            let down = fromTop(distance)
            if grab.starts(down) { return true }
            guard let root = window.contentView, let frame = root.superview else { return false }
            return root.hitTest(frame.convert(down.locationInWindow, from: nil)) is WindowDragArea.DragView
        }
        let margin = window.frame.height - content.convert(content.bounds, to: nil).maxY
        check(grab.edge == band - margin, "the page's edge is the band less the margin above the page (\(grab.edge) + \(margin) = \(band))")
        check(movesWindow(0.5) && movesWindow(margin + 1) && movesWindow(band - 0.5), "the top half bar, from the window's edge, moves the window")
        check(!movesWindow(band + 0.5) && !movesWindow(band + 6), "below it the page keeps its press")
        check(systemDragPoints(window, dock: dock).isEmpty, "macOS moves the window from nowhere under the titlebar (\(systemDragPoints(window, dock: dock).prefix(3)))")
        check(grab.starts(event(.leftMouseDown, y: 4)) && grab.starts(event(.leftMouseDown, y: grab.edge - 1)) && !grab.starts(event(.leftMouseDown, y: grab.edge + 1)),
              "the page's own edge ends where the band does")

        let zoomed = window.isZoomed
        check(!grab.observe(event(.leftMouseDown, y: 4, clicks: 2)), "a double-click on the edge is Ikago's")
        _ = grab.observe(event(.leftMouseUp, y: 4, clicks: 2))
        try? await Task.sleep(for: .milliseconds(400))
        check(window.isZoomed != zoomed, "a double-click on the edge zooms the window")
        _ = grab.observe(event(.leftMouseDown, y: 4, clicks: 2))
        _ = grab.observe(event(.leftMouseUp, y: 4, clicks: 2))
        try? await Task.sleep(for: .milliseconds(400))

        LayoutSwitch.set(tabs: true, state: state)
        try? await Task.sleep(for: .milliseconds(400))
        check(!grab.active && !grab.starts(event(.leftMouseDown, y: 4)), "Top Tabs leaves the page's edge to the page")
        check(grab.observe(event(.leftMouseDown, y: 4, clicks: 2)), "and its double-clicks")
        _ = grab.observe(event(.leftMouseUp, y: 4, clicks: 2))
        LayoutSwitch.set(tabs: false, state: state)
        try? await Task.sleep(for: .milliseconds(400))
        await addressBar(browser, window: window, grab: grab, check: check)
    }

    /// Points under the titlebar (window coordinates, every 8 pt) where macOS would move the window by itself, without
    /// asking Ikago (`TitlebarDragRegion`); a point off the window when AppKit no longer answers. The docked sidebar's
    /// column is left out: it is the window's own surface (with glass off it always was), and a press on its empty chrome
    /// moves the window either way.
    static func systemDragPoints(_ window: NSWindow, dock: CGFloat) -> [NSPoint] {
        guard let region = TitlebarDragRegion(window: window) else { return [NSPoint(x: -1, y: -1)] }
        // Clear of the window's own edges, which are macOS's for resizing.
        return stride(from: max(12, dock), to: window.frame.width - 12, by: 8).flatMap { x in
            stride(from: window.contentLayoutRect.maxY + 2, to: window.frame.height - 2, by: 8).map { NSPoint(x: x, y: $0) }
        }.filter { region.drags(at: $0) }
    }

    /// The Sidebar layout's address bar above the page: its field at rest is a drag area that clicks, not a button.
    private static func addressBar(_ browser: BrowserWindowController, window: NSWindow, grab: PageWindowGrab,
                                   check: (Bool, String) -> Void) async {
        let state = browser.state
        let dock = state.sidebarVisible ? CGFloat(state.sidebarWidth) : 0
        let before = state.browserPreferences.addressAbovePage, layout = state.chromeLayout
        defer { state.browserPreferences.addressAbovePage = before; state.chromeLayout = layout }
        state.browserPreferences.addressAbovePage = true
        // A control that shows at rest (Reload and Site & Extensions wait for the pointer).
        state.chromeLayout.address = [.share]
        try? await Task.sleep(for: .milliseconds(600))
        guard let root = window.contentView, let frame = LayoutChecks.frames["tabs-address"] else {
            return check(false, "the address bar above the page is laid out")
        }
        func event(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) -> NSEvent {
            let point = CGPoint(x: x, y: root.isFlipped ? y : root.bounds.height - y)
            return NSEvent.mouseEvent(with: type, location: root.convert(point, to: nil), modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func hit(x: CGFloat) -> NSView? {
            guard let superview = root.superview else { return nil }
            return root.hitTest(superview.convert(event(.leftMouseDown, x: x, y: frame.midY).locationInWindow, from: nil))
        }
        // Left of centre, over the address text's own row but clear of the controls inside the field's end.
        let empty = frame.minX + frame.width * 0.45
        guard let area = hit(x: empty) as? WindowDragArea.DragView else {
            return check(false, "the field at rest is a drag area")
        }
        check(true, "the field at rest is a drag area")
        check(hit(x: frame.maxX - 16) !== area, "the controls at the field's end keep their own clicks")

        // The page's top moves nothing here: the bar is the window's handle, and the page below it keeps its presses.
        let content = browser.content.view
        func pageEvent(y: CGFloat, clicks: Int = 1) -> NSEvent {
            let point = CGPoint(x: content.bounds.midX, y: content.isFlipped ? y : content.bounds.height - y)
            return NSEvent.mouseEvent(with: .leftMouseDown, location: content.convert(point, to: nil), modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                      context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
        }
        check(!grab.active && !grab.starts(pageEvent(y: 2)) && !grab.starts(pageEvent(y: 12)), "with the address bar above the page, the page moves no window")
        // Nothing under the bar is a drag area either: the page starts right where the bar ends.
        if let bar = LayoutChecks.frames["tabs-toolbar"], let superview = root.superview {
            let below = stride(from: 0.5, through: 12, by: 1.5).map { offset -> (CGFloat, String) in
                let y = bar.maxY + offset
                let view = root.hitTest(superview.convert(event(.leftMouseDown, x: bar.midX, y: y).locationInWindow, from: nil))
                return (offset, view.map { String(describing: type(of: $0)) } ?? "nil")
            }
            print("IKTEST pagegrab below-bar bar=\(bar) " + below.map { "\($0.0):\($0.1)" }.joined(separator: " "))
            check(!below.contains { $0.1.contains("DragView") }, "nothing just below the address bar moves the window")
            let strip = root.hitTest(superview.convert(event(.leftMouseDown, x: bar.minX + 4, y: bar.maxY - 2).locationInWindow, from: nil))
            check(!(strip is WindowDragArea.DragView), "nor does the bar's own strip under the field")
        } else {
            check(false, "the bar above the page is laid out")
        }
        check(grab.observe(pageEvent(y: 2, clicks: 2)), "and its double-clicks stay with the page")
        check(systemDragPoints(window, dock: dock).isEmpty, "with the bar above the page too, macOS moves the window from nowhere under the titlebar (\(systemDragPoints(window, dock: dock).prefix(3)))")

        let editing = browser.isEditingAddress
        area.mouseDown(with: event(.leftMouseDown, x: empty, y: frame.midY))
        area.mouseDragged(with: event(.leftMouseDragged, x: empty + 2, y: frame.midY))
        area.mouseUp(with: event(.leftMouseUp, x: empty + 2, y: frame.midY))
        try? await Task.sleep(for: .milliseconds(200))
        check(browser.isEditingAddress && !editing, "a click that moves less than the slop opens the address")
        browser.dismissCommandPalette()
        try? await Task.sleep(for: .milliseconds(300))
    }
}
#endif
