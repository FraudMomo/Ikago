import AppKit
import WebKit
import IKCEFBridge

/// In the Sidebar layout with the address in the sidebar, the top of the page moves the window: a thin line along the
/// window's top edge (`band`), measured from that edge, so the margin above the page (which moves
/// the window too) counts in it. With the address bar above the page only the bar moves the window, and Top Tabs has
/// its tab row for that. Fixed, with no settings. A local event monitor only watches the mouse, never
/// consumes a single press: the page gets every press at once, so clicks, selection and scrolling stay immediate, and no
/// view, padding or overlay is added. After a brief `hold` (0.12 s) without moving, the page's press ends away from what
/// was pressed and becomes a native window drag. A double-click on the edge zooms the window; modified clicks and
/// presses that move first stay with the page.
@MainActor
final class PageWindowGrab {
    static let hold: TimeInterval = 0.12, slop: CGFloat = 6
    /// Marks Ikago's own page surfaces (internal pages, error and empty pages) as grabbable like web pages.
    static let pageSurface = NSUserInterfaceItemIdentifier("ikago.page-surface")
    private let state: BrowserState
    private weak var content: NSView?
    private var monitor: Any?
    private var press: NSEvent?
    private var timer: Timer?
    /// The real mouse-up that follows a grab; the page already had its release.
    private var swallowsUp = false

    /// How far down from the window's top edge the band reaches: a thin line, enough to grab without taking from the page.
    let band: CGFloat = 15

    /// How far down from the page's top the band reaches: what is left of it below the margin above the page.
    var edge: CGFloat { max(0, band - marginAbovePage) }

    /// Top Tabs has its tab row for moving the window, and the address bar above the page is its own bar, so the
    /// page's edge stays the page's there.
    var active: Bool { !state.usesTabsLayout && !state.showsPageAddressBar }

    /// What sits between the window's top edge and the page: the window's margin, which is a drag area itself.
    private var marginAbovePage: CGFloat {
        guard let content, let window = content.window else { return 0 }
        return max(0, window.frame.height - content.convert(content.bounds, to: nil).maxY)
    }

    init(content: NSView, state: BrowserState) {
        self.state = state
        self.content = content
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.observe(event) ?? true } ? event : nil
        }
    }

    /// Ends watching; the window controller calls it when its window closes.
    func stop() {
        cancel()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Whether the event continues to the page.
    func observe(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            cancel()
            swallowsUp = false
            if active, event.clickCount == 2, plain(event), onEdge(event), let window = event.window {
                window.zoom(nil)
                swallowsUp = true
                return false
            }
            guard starts(event) else { return true }
            press = event
            let timer = Timer(timeInterval: Self.hold, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.grab() } }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        case .leftMouseDragged:
            guard let press else { return true }
            let a = press.locationInWindow, b = event.locationInWindow
            if hypot(a.x - b.x, a.y - b.y) > Self.slop { cancel() }
        default:
            cancel()
            if swallowsUp { swallowsUp = false; return false }
        }
        return true
    }

    private func cancel() {
        timer?.invalidate()
        timer = nil
        press = nil
    }

    /// A plain single press on the page itself, within `edge` points of the page's top (`band` from the window's).
    func starts(_ event: NSEvent) -> Bool {
        active && event.clickCount == 1 && plain(event) && onEdge(event)
    }

    private func plain(_ event: NSEvent) -> Bool { event.modifierFlags.isDisjoint(with: [.command, .shift, .control, .option]) }

    /// Whether the event is on the page itself, within `edge` points of the page's top (`band` from the window's).
    func onEdge(_ event: NSEvent) -> Bool {
        guard let window = content?.window, event.window === window else { return false }
        return onEdge(at: event.locationInWindow)
    }

    /// Whether a press at `location` (window coordinates) would be on the page's edge; Performance Stats draws it.
    func onEdge(at location: NSPoint) -> Bool {
        guard active, let content, let window = content.window, let root = window.contentView, let frame = root.superview else { return false }
        let point = content.convert(location, from: nil)
        let top = content.isFlipped ? point.y : content.bounds.height - point.y
        let depth = edge
        guard depth > 0, top >= 0, top <= depth, point.x >= 0, point.x <= content.bounds.width else { return false }
        // Split headers, the find bar and other overlays keep their own clicks.
        var view = root.hitTest(frame.convert(location, from: nil))
        while let current = view, !(current is WKWebView || current is IKCEFPage || current.identifier == Self.pageSurface) { view = current.superview }
        return view != nil
    }

    private func grab() {
        guard let press, let window = press.window, NSEvent.pressedMouseButtons & 1 == 1 else { return cancel() }
        cancel()
        // AppKit routes a mouse-up to the view that took the press, here the page. Releasing it
        // far outside ends the press and any selection without clicking what was pressed (as when
        // a press is released elsewhere); the real release after the drag is dropped.
        if let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000), modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                       context: nil, eventNumber: press.eventNumber, clickCount: 1, pressure: 0) {
            window.sendEvent(up)
        }
        swallowsUp = true
        // Movable only for the system drag, like `WindowDragArea`.
        let movable = window.isMovable
        window.isMovable = true
        window.performDrag(with: press)
        window.isMovable = movable
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
