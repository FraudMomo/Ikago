import AppKit
import IKCEFBridge

/// Docks Chromium's DevTools beside the page: on the left, right, top or bottom, resizable by a divider between the
/// two, with a slim bar to change sides or close it. DevTools stays a separate native window, because CEF crashes if it
/// is embedded as a view in this style, but with no frame, a child of Ikago's window over the room the page leaves it.
///
/// The page view keeps filling its pane, as every page does; the dock only asks it for room along one edge
/// (`IKCEFPage.contentInsets`), and Chromium's view fills the rest. The divider and bar are the page view's own
/// subviews, and DevTools' window is placed from the page's `geometryHandler`, which runs in the page's own layout pass.
/// So everything moves together as the window or a split pane is resized, live, and nothing else in the window has to
/// know about the dock. (It once moved the page view itself and caught up on `NSWindow.didUpdateNotification`, which
/// doesn't come during a live resize: the page and DevTools jumped back to their old sizes until the mouse went up.)
@MainActor
final class DevToolsDock {
    enum Side: String, CaseIterable { case left, right, top, bottom }

    /// Where each part goes inside the page's area (non-flipped coordinates).
    struct Frames: Equatable { var page, divider, bar, tools: NSRect }

    private weak var page: IKCEFPage?
    private var tools: NSWindow?
    private var divider: DevToolsDivider?
    private var bar: DevToolsBar?
    private var updates: NSObjectProtocol?
    /// Asks the page to close DevTools (the same as ⌥⌘I).
    var close: () -> Void = {}
    /// The page is shown somewhere else for now (element fullscreen, picture in picture): DevTools steps aside and the
    /// page takes all its room.
    var isAway: () -> Bool = { false }

    static let minimumTools: CGFloat = 220, minimumPage: CGFloat = 240, defaultShare: CGFloat = 0.42
    private static let sideKey = "DevToolsDockSide", shareKey = "DevToolsDockShare"

    /// One side and size for every tab, saved for the next launch: DevTools opens where it was last left.
    private(set) var side: Side
    /// DevTools' share of the page's area along the side's axis. Saved when a drag ends, not on every step.
    private(set) var share: CGFloat

    /// Test runs share the app's defaults with the person's Ikago (Debug builds have its bundle ID): they neither read
    /// nor save the dock's place.
    private static var defaults: UserDefaults? { WebProfiles.isTestMode ? nil : .standard }

    init(page: IKCEFPage) {
        self.page = page
        side = Side(rawValue: Self.defaults?.string(forKey: Self.sideKey) ?? "") ?? .right
        let saved = Self.defaults?.double(forKey: Self.shareKey) ?? 0
        share = saved > 0 && saved < 1 ? saved : Self.defaultShare
    }

    var isAttached: Bool { tools != nil }

    func attach(_ window: NSWindow?) {
        guard let window else { return detach() }
        tools = window
        Self.removeFrame(of: window)
        page?.geometryHandler = { [weak self] in MainActor.assumeIsolated { self?.place() } }
        relayout()
    }

    /// No Chromium frame, and marked as Ikago's dock so `ChromiumWindowGuard` leaves it alone.
    static func removeFrame(of window: NSWindow) {
        window.identifier = ChromiumWindowGuard.dockedDevTools
        window.styleMask = [.borderless]
        window.hasShadow = false
        window.isMovable = false
        window.alphaValue = 1
    }

    func move(to side: Side) {
        guard side != self.side else { return }
        self.side = side
        Self.defaults?.set(side.rawValue, forKey: Self.sideKey)
        relayout()
    }

    /// The layout for a side and share of the page's area: the bar heads the DevTools area, and the divider sits in its
    /// own gap, so the page never competes with it for the mouse.
    static func frames(in bounds: NSRect, side: Side, share: CGFloat) -> Frames {
        let horizontal = side == .left || side == .right
        let length = horizontal ? bounds.width : bounds.height
        let gap = DevToolsDivider.thickness
        let toolsLength = max(0, min(max(length * share, minimumTools), length - minimumPage - gap)).rounded()
        let pageLength = max(0, length - toolsLength - gap)
        var page = bounds, divider = bounds, area = bounds
        switch side {
        case .right:
            page.size.width = pageLength
            divider = NSRect(x: bounds.minX + pageLength, y: bounds.minY, width: gap, height: bounds.height)
            area = NSRect(x: divider.maxX, y: bounds.minY, width: toolsLength, height: bounds.height)
        case .left:
            area = NSRect(x: bounds.minX, y: bounds.minY, width: toolsLength, height: bounds.height)
            divider = NSRect(x: area.maxX, y: bounds.minY, width: gap, height: bounds.height)
            page = NSRect(x: divider.maxX, y: bounds.minY, width: pageLength, height: bounds.height)
        case .bottom:
            area = NSRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: toolsLength)
            divider = NSRect(x: bounds.minX, y: area.maxY, width: bounds.width, height: gap)
            page = NSRect(x: bounds.minX, y: divider.maxY, width: bounds.width, height: pageLength)
        case .top:
            page.size.height = pageLength
            divider = NSRect(x: bounds.minX, y: bounds.minY + pageLength, width: bounds.width, height: gap)
            area = NSRect(x: bounds.minX, y: divider.maxY, width: bounds.width, height: toolsLength)
        }
        let barHeight = min(DevToolsBar.height, area.height)
        let bar = NSRect(x: area.minX, y: area.maxY - barHeight, width: area.width, height: barHeight)
        let tools = NSRect(x: area.minX, y: area.minY, width: area.width, height: area.height - barHeight)
        return Frames(page: page, divider: divider, bar: bar, tools: tools)
    }

    /// The page's room beside the dock: its bounds below the top inset (the bars over the page stay above DevTools).
    private func area(of page: IKCEFPage) -> NSRect {
        NSRect(x: 0, y: 0, width: page.bounds.width, height: max(0, page.bounds.height - page.topInset))
    }

    private static func insets(of page: NSRect, in area: NSRect) -> NSEdgeInsets {
        NSEdgeInsets(top: area.maxY - page.maxY, left: page.minX - area.minX, bottom: page.minY - area.minY, right: area.maxX - page.maxX)
    }

    /// Takes the room for the current side and share now, rather than at the next layout.
    private func relayout() {
        guard let page, tools != nil else { return }
        page.needsLayout = true
        page.layoutSubtreeIfNeeded()
    }

    /// Called by the page in each layout, before its Chromium view is placed, and as it moves or is hidden or shown.
    /// Cheap when nothing changed.
    private func place() {
        guard let tools, let page else { return }
        if isAway() {
            page.contentInsets = NSEdgeInsets()
            return hideTools()
        }
        let frames = Self.frames(in: area(of: page), side: side, share: share)
        // In the page's layout this comes before Chromium's view is placed, so it takes the rest at once.
        let insets = Self.insets(of: frames.page, in: area(of: page))
        if !NSEdgeInsetsEqual(insets, page.contentInsets) { page.contentInsets = insets }
        place(dividerView(in: page), at: frames.divider)
        place(barView(in: page), at: frames.bar)
        bar?.side = side
        guard let parent = page.window, parent.isVisible, !page.isHiddenOrHasHiddenAncestor else { return hideTools() }
        watch(parent)
        let screen = parent.convertToScreen(page.convert(frames.tools, to: nil))
        if tools.frame.size != screen.size {
            tools.setFrame(screen, display: true)
        } else if tools.frame.origin != screen.origin {
            tools.setFrameOrigin(screen.origin)
        }
        if tools.parent !== parent {
            tools.parent?.removeChildWindow(tools)
            parent.addChildWindow(tools, ordered: .above)
            tools.orderFront(nil)
        }
    }

    /// The page can move in its window without being resized (a pane beside it closing, the sidebar sliding in), which
    /// runs no layout of its own: the window's update after each event catches that, for this window only.
    private func watch(_ window: NSWindow) {
        guard updates == nil else { return }
        updates = NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
    }

    private func hideTools() {
        guard let tools else { return }
        tools.parent?.removeChildWindow(tools)
        if tools.isVisible { tools.orderOut(nil) }
        if let updates { NotificationCenter.default.removeObserver(updates) }
        updates = nil
    }

    private func place(_ view: NSView, at frame: NSRect) {
        view.isHidden = false
        if view.frame != frame { view.frame = frame; view.window?.invalidateCursorRects(for: view) }
    }

    private func dividerView(in page: NSView) -> DevToolsDivider {
        let view = divider ?? DevToolsDivider { [weak self] point in self?.dragged(to: point) } ended: { [weak self] in self?.saveShare() }
        divider = view
        view.vertical = side == .left || side == .right
        if view.superview !== page { page.addSubview(view, positioned: .above, relativeTo: nil) }
        return view
    }

    private func barView(in page: NSView) -> DevToolsBar {
        let view = bar ?? DevToolsBar { [weak self] side in self?.move(to: side) } close: { [weak self] in self?.close() }
        bar = view
        if view.superview !== page { page.addSubview(view, positioned: .above, relativeTo: nil) }
        return view
    }

    /// The divider's middle follows the pointer, in the page view's coordinates.
    func dragged(to point: NSPoint) {
        guard let page else { return }
        let area = area(of: page), half = DevToolsDivider.thickness / 2
        let length: CGFloat, toolsLength: CGFloat
        switch side {
        case .right: length = area.width; toolsLength = area.maxX - point.x - half
        case .left: length = area.width; toolsLength = point.x - area.minX - half
        case .bottom: length = area.height; toolsLength = point.y - area.minY - half
        case .top: length = area.height; toolsLength = area.maxY - point.y - half
        }
        guard length > Self.minimumTools + Self.minimumPage else { return }
        let next = min(max(toolsLength, Self.minimumTools), length - Self.minimumPage) / length
        guard abs(next - share) * length >= 0.5 else { return }
        share = next
        relayout()
    }

    func saveShare() { Self.defaults?.set(Double(share), forKey: Self.shareKey) }

    private func detach() {
        hideTools()
        divider?.removeFromSuperview()
        divider = nil
        bar?.removeFromSuperview()
        bar = nil
        tools = nil
        page?.geometryHandler = nil
        page?.contentInsets = NSEdgeInsets()
    }

    #if DEBUG
    /// What checks measure: Chromium's view, the divider and DevTools' window, in the page view's coordinates.
    var placedForChecks: (content: NSRect, divider: NSRect?, tools: NSRect?)? {
        guard let page, let window = page.window else { return nil }
        let tools = self.tools.flatMap { $0.isVisible ? page.convert(window.convertFromScreen($0.frame), from: nil) : nil }
        return (page.contentFrame, divider.flatMap { $0.isHidden ? nil : $0.frame }, tools)
    }
    #endif
}
