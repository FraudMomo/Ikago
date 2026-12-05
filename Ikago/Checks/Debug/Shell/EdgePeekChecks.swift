#if DEBUG
import AppKit

/// The hidden sidebar's (or Top Tabs' rail's) slide in from the window's left edge: touching the edge peeks it, it
/// slides away again once the pointer is elsewhere, and resizing the window never brings it in. A pretend pointer
/// (`RailTrackingView.pretendScreenPointer`) stands where the person's would; the real one is never moved.
@MainActor
enum EdgePeekChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST edgepeek \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        guard let window = browser.window, let root = window.contentView else {
            print("IKTEST edgepeekchecks FAIL no window")
            return
        }
        let state = browser.state, chrome = browser.chrome
        let saved = (state.sidebarVisible, state.browserPreferences.sidebarEdgePeek, state.browserPreferences.sidebarTopTabs, window.frame)
        defer {
            RailTrackingView.pretendScreenPointer = nil
            LayoutSwitch.set(tabs: saved.2 == true, state: state)
            state.sidebarVisible = saved.0
            state.browserPreferences.sidebarEdgePeek = saved.1
            window.setFrame(saved.3, display: true)
            chrome.peeking = false
        }
        window.setFrame(NSRect(x: saved.3.minX, y: saved.3.minY, width: max(saved.3.width, 1000), height: max(saved.3.height, 700)), display: true)

        func edgeTracker() -> RailTrackingView? {
            var found: RailTrackingView?
            func walk(_ view: NSView) {
                if let tracker = view as? RailTrackingView {
                    let width = tracker.convert(tracker.bounds, to: nil).width
                    if abs(width - 10) < 0.5 { found = tracker }
                }
                view.subviews.forEach(walk)
            }
            walk(root)
            return found
        }
        func leftEdge(_ inset: CGFloat) -> NSPoint { NSPoint(x: window.frame.minX + inset, y: window.frame.midY) }
        func steady() async { try? await Task.sleep(for: .milliseconds(500)) }

        for topTabs in [false, true] {
            let name = topTabs ? "Top Tabs" : "sidebar"
            LayoutSwitch.set(tabs: topTabs, state: state)
            state.browserPreferences.sidebarEdgePeek = true
            state.sidebarVisible = false
            chrome.peeking = false
            RailTrackingView.pretendScreenPointer = NSPoint(x: window.frame.midX, y: window.frame.midY)
            await steady()
            guard let edge = edgeTracker() else { check(false, "\(name): the edge tracker is in the window"); continue }

            // The person moves to the edge, then away from the window's chrome without ever reaching the sidebar.
            edge.simulatePointer(at: leftEdge(2))
            edge.simulatePointer(at: leftEdge(8))
            try? await Task.sleep(for: .milliseconds(300))
            check(chrome.peeking, "\(name): touching the left edge slides it in")
            chrome.peekHovered = false
            edge.simulatePointer(at: NSPoint(x: window.frame.midX, y: window.frame.midY))
            try? await Task.sleep(for: .milliseconds(1200))
            check(!chrome.peeking, "\(name): left behind by a pointer that never reached it, it slides away")

            // Resizing from the left edge, the corner and the right edge: the pointer rests on the frame the whole time.
            let start = window.frame
            var revealed = false
            func resize(_ steps: [NSRect], pointer: (NSRect) -> NSPoint) async {
                for frame in steps {
                    window.setFrame(frame, display: true)
                    RailTrackingView.pretendScreenPointer = pointer(frame)
                    try? await Task.sleep(for: .milliseconds(40))
                    if chrome.peeking { revealed = true }
                }
                try? await Task.sleep(for: .milliseconds(500))
                if chrome.peeking { revealed = true }
            }
            func steps(_ count: Int, _ make: (CGFloat) -> NSRect) -> [NSRect] { (1...count).map { make(CGFloat($0) / CGFloat(count)) } }
            // Left edge, widening then narrowing; the pointer stays 2 pt inside it.
            await resize(steps(12) { NSRect(x: start.minX - 80 * $0, y: start.minY, width: start.width + 80 * $0, height: start.height) }) { NSPoint(x: $0.minX + 2, y: $0.midY) }
            await resize(steps(12) { NSRect(x: start.minX - 80 + 160 * $0, y: start.minY, width: start.width + 80 - 160 * $0, height: start.height) }) { NSPoint(x: $0.minX + 2, y: $0.midY) }
            // The bottom-left corner.
            await resize(steps(10) { NSRect(x: start.minX + 60 * $0, y: start.minY + 40 * $0, width: start.width - 60 * $0, height: start.height - 40 * $0) }) { NSPoint(x: $0.minX + 1, y: $0.minY + 1) }
            // The right edge, with the window's left edge fixed.
            window.setFrame(start, display: true)
            await resize(steps(10) { NSRect(x: start.minX, y: start.minY, width: start.width - 100 * $0, height: start.height) }) { NSPoint(x: $0.maxX - 2, y: $0.midY) }
            check(!revealed, "\(name): resizing the window never slides it in")

            // Slid in by the pointer at the edge, then the window changes size under it and the pointer leaves: it still goes.
            window.setFrame(start, display: true)
            RailTrackingView.pretendScreenPointer = leftEdge(2)
            edge.simulatePointer(at: leftEdge(2))
            edge.simulatePointer(at: leftEdge(7))
            try? await Task.sleep(for: .milliseconds(300))
            let slidIn = chrome.peeking
            window.setFrame(NSRect(x: start.minX, y: start.minY, width: start.width - 90, height: start.height), display: true)
            try? await Task.sleep(for: .milliseconds(300))
            edge.simulatePointer(at: NSPoint(x: window.frame.midX, y: window.frame.midY))
            try? await Task.sleep(for: .milliseconds(1200))
            check(slidIn && !chrome.peeking, "\(name): slid in at the edge, the window resized, the pointer gone: it slides away")
            RailTrackingView.pretendScreenPointer = nil
        }
        print("IKTEST edgepeekchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
