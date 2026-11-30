import AppKit

@MainActor
enum CEFPageGrabChecks {
    static func run(_ shell: BrowserWindowController) throws {
        guard let window = shell.window else { throw CEFError.noResult }
        let content = shell.content.view
        let grab = PageWindowGrab(content: content, state: shell.state)
        defer { grab.stop() }
        func event(y: CGFloat, modifiers: NSEvent.ModifierFlags = [], clicks: Int = 1) throws -> NSEvent {
            let point = CGPoint(x: content.bounds.midX, y: content.isFlipped ? y : content.bounds.height - y)
            guard let event = NSEvent.mouseEvent(with: .leftMouseDown, location: content.convert(point, to: nil),
                modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1) else { throw CEFError.noResult }
            return event
        }
        // Top Tabs moves the window from its tab row; the page's edge stays the page's.
        if shell.state.usesTabsLayout {
            guard try !grab.starts(event(y: 2)) else { throw CEFError.script("Top Tabs grabbed the page's edge.") }
            return print("CEF_PAGE_GRAB_OK tabs-layout-off")
        }
        // The band is a thin line from the window’s top edge, so the margin above the page counts in it.
        let band = grab.band
        let margin = window.frame.height - content.convert(content.bounds, to: nil).maxY
        guard abs(grab.band - band) < 0.01, abs(grab.edge - max(0, band - margin)) < 0.01,
              try grab.starts(event(y: 2)),
              try grab.starts(event(y: grab.edge - 1)),
              try !grab.starts(event(y: grab.edge + 3)),
              try !grab.starts(event(y: 30)),
              try !grab.starts(event(y: 2, modifiers: .command)),
              try !grab.starts(event(y: 2, clicks: 2)) else {
            throw CEFError.script("CEF page-edge grab eligibility or click exclusion failed.")
        }
        // macOS itself moves the window from nowhere over a Chromium page under the titlebar, as over a WebKit page
        // (`IKCEFTitlebarGuard`): it did across the titlebar's whole height.
        guard let region = TitlebarDragRegion(window: window) else { throw CEFError.script("AppKit no longer tells where the titlebar drags.") }
        // Clear of the window's own edges, which are macOS's for resizing.
        let page = content.convert(content.bounds, to: nil).intersection(NSRect(origin: .zero, size: window.frame.size).insetBy(dx: 8, dy: 0))
        let over = stride(from: page.minX + 4, to: page.maxX - 4, by: 8).flatMap { x in
            stride(from: window.contentLayoutRect.maxY + 2, to: window.frame.height - 2, by: 8).map { NSPoint(x: x, y: $0) }
        }.filter { page.contains($0) && region.drags(at: $0) }
        guard over.isEmpty else { throw CEFError.script("macOS drags the window over the Chromium page's top at \(over.prefix(3)) (window \(window.frame.size)).") }
        // With the address bar above the page only the bar moves the window.
        let before = shell.state.browserPreferences.addressAbovePage
        shell.state.browserPreferences.addressAbovePage = true
        defer { shell.state.browserPreferences.addressAbovePage = before }
        guard try !grab.starts(event(y: 2)) else { throw CEFError.script("The page's edge moved the window under the address bar above the page.") }
        print("CEF_PAGE_GRAB_OK actual-hit-test top-edge modified-double-interior-exclusions address-above-off")
    }
}
