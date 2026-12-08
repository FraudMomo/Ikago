#if DEBUG
import AppKit

/// Docked DevTools on a Chromium tab follows every resize in the same layout pass: dragging the divider, resizing the
/// window (as a live resize does, with no event-loop turn in between) and moving to each side. Nothing springs back
/// afterwards, the page's view keeps filling its pane, and closing gives the page all its room again. Run it with
/// `engine:chromium` and a page open.
@MainActor
enum DevToolsDockChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ label: String) {
            print("IKTEST devtoolsdock \(value ? "PASS" : "FAIL") \(label)")
            if !value { failures += 1 }
        }
        defer { print("IKTEST devtoolsdockchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)") }
        func wait(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
            for _ in 0..<Int(seconds * 10) { if condition() { return true }; try? await Task.sleep(for: .milliseconds(100)) }
            return condition()
        }
        guard let window = browser.window, let tab = browser.activeController?.page as? CEFWebTab else {
            return check(false, "a Chromium tab is in front")
        }
        let page = tab.page, dock = tab.dockForChecks
        browser.state.developerTools = true
        try? await Task.sleep(for: .milliseconds(300))
        if !tab.isInspectorVisible { browser.toggleDevTools(nil) }
        check(await wait(8) { dock.isAttached && dock.placedForChecks?.tools != nil }, "DevTools docks in the window")
        let startSide = dock.side
        dock.move(to: .right)
        func placed() -> (content: NSRect, divider: NSRect, tools: NSRect)? {
            guard let p = dock.placedForChecks, let divider = p.divider, let tools = p.tools else { return nil }
            return (p.content, divider, tools)
        }
        /// Page, divider and DevTools side by side, filling the page view below its top inset.
        func tiles(_ side: DevToolsDock.Side) -> Bool {
            guard let p = placed() else { return false }
            let area = NSRect(x: 0, y: 0, width: page.bounds.width, height: page.bounds.height - page.topInset)
            let near: (CGFloat, CGFloat) -> Bool = { abs($0 - $1) < 1.5 }
            switch side {
            case .right: return near(p.content.maxX, p.divider.minX) && near(p.divider.maxX, p.tools.minX) && near(p.tools.maxX, area.maxX)
            case .left: return near(p.tools.minX, area.minX) && near(p.tools.maxX, p.divider.minX) && near(p.divider.maxX, p.content.minX)
            case .bottom: return near(p.tools.minY, area.minY) && near(p.divider.minY, p.tools.maxY + DevToolsBar.height) && near(p.divider.maxY, p.content.minY)
            case .top: return near(p.content.maxY, p.divider.minY) && near(p.divider.maxY, p.tools.minY) && near(p.tools.maxY + DevToolsBar.height, area.maxY)
            }
        }
        check(tiles(.right), "page, divider and DevTools tile the page's area on the right")
        check(page.autoresizingMask.contains(.width) && page.frame == page.superview?.bounds, "the page's view keeps filling its pane")

        // The divider: each step lands at once, and nothing springs back after the drag ends. From the middle.
        dock.dragged(to: NSPoint(x: page.bounds.midX, y: page.bounds.midY))
        guard let before = placed() else { return check(false, "placed before dragging") }
        for step in 1...6 {
            dock.dragged(to: NSPoint(x: before.divider.midX - CGFloat(step) * 30, y: before.divider.midY))
            check(tiles(.right) && abs((placed()?.divider.midX ?? 0) - (before.divider.midX - CGFloat(step) * 30)) < 2,
                  "divider step \(step) moves page and DevTools together, at once")
            if !tiles(.right) || abs((placed()?.divider.midX ?? 0) - (before.divider.midX - CGFloat(step) * 30)) >= 2 {
                print("IKTEST devtoolsdock placed=\(String(describing: placed())) page=\(page.bounds) wanted=\(before.divider.midX - CGFloat(step) * 30)")
            }
        }
        dock.saveShare()
        let dragged = placed()
        try? await Task.sleep(for: .milliseconds(800))
        check(placed().map { $0.tools == dragged?.tools && $0.content == dragged?.content } == true, "nothing springs back after the drag")

        // The window grows and shrinks with no turn of the event loop, as in a live resize.
        let frame = window.frame
        for delta in [160.0, -220.0, 60.0] {
            var next = window.frame
            next.size.width += delta
            window.setFrame(next, display: true)
            window.contentView?.layoutSubtreeIfNeeded()
            check(tiles(.right), "a window resize by \(Int(delta)) pt moves DevTools in the same pass")
            if !tiles(.right) { print("IKTEST devtoolsdock placed=\(String(describing: placed())) page=\(page.bounds) window=\(window.frame)") }
        }
        window.setFrame(frame, display: true)
        try? await Task.sleep(for: .milliseconds(500))
        let settled = placed()
        try? await Task.sleep(for: .milliseconds(800))
        check(tiles(.right) && placed().map { $0.tools == settled?.tools } == true, "after resizing, DevTools stays put")

        for side in [DevToolsDock.Side.bottom, .left, .top, .right] {
            dock.move(to: side)
            check(tiles(side), "docked \(side.rawValue), it tiles the page's area at once")
        }

        // Closing gives the page all its room.
        dock.move(to: startSide)
        browser.toggleDevTools(nil)
        check(await wait(5) { !dock.isAttached }, "DevTools closes")
        check(page.contentFrame.width == page.bounds.width && page.contentFrame.minX == 0, "the page has all its room again")
    }
}
#endif
