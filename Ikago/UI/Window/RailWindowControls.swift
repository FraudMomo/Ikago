import AppKit
import SwiftUI

/// Traffic lights Ikago draws itself where the system's can't go: in a column at the top of the sidebar's icon rail
/// (`SidebarRail`), gliding into the full sidebar's row with Expand. The system buttons are hidden meanwhile. Close
/// closes the window, minimize minimizes it, and zoom goes full screen. The buttons sit just above the shell and below a
/// page lifted for video fullscreen.
@MainActor
final class RailWindowControls {
    private weak var window: NSWindow?
    private let model = RailControlsModel()
    private var host: LightsHost?
    /// The system's lights' size and spacing, so Ikago's match them.
    private var measured: (spacing: CGFloat, size: CGFloat)?

    init(window: NSWindow) { self.window = window }

    var isShown: Bool { host != nil }
    var hostView: NSView? { host }
    var debugFrame: String { host.map { "frame=\($0.frame) hidden=\($0.isHidden) alpha=\($0.alphaValue)" } ?? "none" }

    private func measure() {
        guard measured == nil, let close = window?.standardWindowButton(.closeButton),
              let zoom = window?.standardWindowButton(.zoomButton), close.superview === zoom.superview else { return }
        measured = ((zoom.frame.minX - close.frame.minX) / 2, close.frame.width)
    }

    /// Just above `shell`, so a page lifted for video fullscreen stays on top. Never relative to the first subview:
    /// with the frosted window that is the window's material, and the whole shell covered the buttons.
    func show(above shell: NSView?) {
        guard let window, let content = window.contentView else { return }
        measure()
        // New lights start unseen: whether and how they appear is `TrafficLightsMotion`'s.
        let host = self.host ?? LightsHost(rootView: RailControlsView(model: model, window: window), model: model)
        if self.host == nil { host.alphaValue = 0 }
        host.sizingOptions = []
        host.safeAreaRegions = []
        let anchor = shell?.superview === content ? shell : content.subviews.last { !($0 is LightsHost) }
        let subviews = content.subviews
        if let anchor, let at = subviews.firstIndex(of: anchor), subviews.firstIndex(of: host) == at + 1 {} else {
            content.addSubview(host, positioned: .above, relativeTo: anchor)
        }
        self.host = host
    }

    func hide() {
        model.hovering = false
        host?.removeFromSuperview()
        host = nil
    }

    /// The host's new frame, and how far it moved (nothing for a host that had no place yet).
    private func move(_ host: NSView, to frame: NSRect) -> CGPoint {
        let before = host.frame
        if before != frame { host.frame = frame }
        return before.isEmpty ? .zero : CGPoint(x: before.minX - frame.minX, y: before.minY - frame.minY)
    }
}

extension RailWindowControls {
    /// The icon rail's lights: a column in the rail, or, while Expand's full sidebar is out over it, a row in its top
    /// row. The host covers both places and each light glides between them on Expand's own curves, so the lights travel
    /// with the panel instead of jumping. `column`/`row` are the first light's left edge and centre from the top.
    /// `fromRow`: the full sidebar just became the rail, so the lights start in its row, where the system's were, and
    /// glide into the column with the sidebar (`SidebarSlide.animation`).
    @discardableResult
    func placeRail(column: (x: CGFloat, centerFromTop: CGFloat), row: (x: CGFloat, centerFromTop: CGFloat),
                   expanded: Bool, fromRow: Bool = false) -> CGPoint {
        guard let host, let content = host.superview else { return .zero }
        let size = measuredSize, spacing = measuredSpacing
        let long = size + spacing * 2
        // Both layouts in content coordinates from the top: the column's and the row's top-left corners.
        let columnTop = CGPoint(x: column.x, y: column.centerFromTop - size / 2)
        let rowTop = CGPoint(x: row.x, y: row.centerFromTop - size / 2)
        let minX = min(columnTop.x, rowTop.x), minY = min(columnTop.y, rowTop.y)
        let maxX = max(columnTop.x + size, rowTop.x + long), maxY = max(columnTop.y + long, rowTop.y + size)
        let y = content.isFlipped ? content.bounds.minY + minY : content.bounds.maxY - maxY
        let frame = NSRect(x: minX, y: y, width: maxX - minX, height: maxY - minY).integral
        host.autoresizingMask = content.isFlipped ? [.maxXMargin, .maxYMargin] : [.maxXMargin, .minYMargin]
        let shift = move(host, to: frame)
        let travel = RailControlsModel.Travel(column: CGPoint(x: columnTop.x - frame.minX, y: columnTop.y - minY),
                                                    row: CGPoint(x: rowTop.x - frame.minX, y: rowTop.y - minY))
        let first = model.travel == nil || model.size != size || model.spacing != spacing
        model.size = size; model.spacing = spacing; model.vertical = false
        if first || model.travel != travel {
            var transaction = Transaction(); transaction.disablesAnimations = true
            withTransaction(transaction) { model.travel = travel; if first { model.progress = expanded ? 1 : 0 } }
        }
        if fromRow {
            var transaction = Transaction(); transaction.disablesAnimations = true
            withTransaction(transaction) { model.progress = 1 }
            // The host is new here: drawn once in the row, so the glide starts there instead of at its end.
            host.layoutSubtreeIfNeeded()
        }
        let target: CGFloat = expanded ? 1 : 0
        if model.progress != target {
            withAnimation(fromRow ? SidebarSlide.animation : expanded ? RailHover.reveal : RailHover.conceal) { model.progress = target }
        }
        model.target = target
        host.trackLights()
        return shift
    }

    /// The rail just became the full sidebar: its lights glide from the column into the full sidebar's row with it
    /// (`SidebarSlide.animation`), where the system's take over (`done`).
    func glideToRow(done: @escaping @MainActor () -> Void) {
        guard host != nil, model.travel != nil, model.progress != 1 else { return done() }
        model.target = 1
        host?.trackLights()
        withAnimation(SidebarSlide.animation, completionCriteria: .removed) { model.progress = 1 } completion: {
            MainActor.assumeIsolated { done() }
        }
    }

    /// The three lights where they are headed (window coordinates), for the Expand panel's holes and click-through.
    func lightRects(in window: NSWindow) -> [CGRect] {
        guard let host, host.window === window, !host.isHidden, host.alphaValue > 0 else { return [] }
        return model.rects(progress: model.target).map { host.convert($0, to: nil) }
    }

    private var measuredSize: CGFloat { measured?.size ?? 14 }
    private var measuredSpacing: CGFloat { measured?.spacing ?? 23 }
}

/// Takes clicks only on the lights themselves: the host is larger than them while they travel between the rail's
/// column and Expand's row.
private final class LightsHost: NSHostingView<RailControlsView> {
    let model: RailControlsModel
    private var hoverArea: NSTrackingArea?
    init(rootView: RailControlsView, model: RailControlsModel) {
        self.model = model
        super.init(rootView: rootView)
    }
    @MainActor required init(rootView: RailControlsView) { fatalError("init(rootView:) is not used") }
    @MainActor @preconcurrency required dynamic init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Like the system's lights, a click works in a window that isn't in front: it doesn't just bring the window forward.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackLights()
    }

    /// The gaps are part of the hover region. Each button keeps its own click target.
    func trackLights() {
        let group = model.rects(progress: model.target).reduce(CGRect.null) { $0.union($1) }
        let region = group.insetBy(dx: -2, dy: -2)
        guard hoverArea?.rect != region else { return }
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: region, options: [.mouseEnteredAndExited, .activeAlways],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
        model.hovering = window.map { region.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false
    }

    override func mouseEntered(with event: NSEvent) { model.hovering = true }
    override func mouseExited(with event: NSEvent) { model.hovering = false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard model.travel != nil else { return super.hitTest(point) }
        let local = convert(point, from: superview)
        let rects = model.rects(progress: model.progress).map { $0.insetBy(dx: -2, dy: -2) }
        return rects.contains { $0.contains(local) } ? super.hitTest(point) : nil
    }
}

@MainActor
@Observable
final class RailControlsModel {
    var size: CGFloat = 14
    var spacing: CGFloat = 23
    var vertical = false
    var hovering = false
    /// The rail's lights: their column and row places in the host (top-left of the first light, from the host's
    /// top-left), and how far along they are (0 column, 1 row). Nil when the lights are simply a row or a column.
    struct Travel: Equatable { var column: CGPoint; var row: CGPoint }
    var travel: Travel?
    var progress: CGFloat = 0
    @ObservationIgnored var target: CGFloat = 0

    /// Each light's frame in the host (AppKit coordinates of an unflipped host are converted by the caller) at `progress`.
    func offset(_ index: Int, progress: CGFloat) -> CGPoint {
        guard let travel else {
            return vertical ? CGPoint(x: 0, y: CGFloat(index) * spacing) : CGPoint(x: CGFloat(index) * spacing, y: 0)
        }
        let a = CGPoint(x: travel.column.x, y: travel.column.y + CGFloat(index) * spacing)
        let b = CGPoint(x: travel.row.x + CGFloat(index) * spacing, y: travel.row.y)
        return CGPoint(x: a.x + (b.x - a.x) * progress, y: a.y + (b.y - a.y) * progress)
    }

    /// The lights' frames in host coordinates (from the top-left, as SwiftUI lays them out; the host is flipped).
    func rects(progress: CGFloat) -> [CGRect] {
        (0..<3).map { let p = offset($0, progress: progress); return CGRect(x: p.x, y: p.y, width: size, height: size) }
    }
}

/// The three window buttons, drawn like macOS's: coloured while the window is key, grey otherwise,
/// symbols on all three while the pointer is over any of them.
struct RailControlsView: View {
    let model: RailControlsModel
    weak var window: NSWindow?
    @Environment(\.controlActiveState) private var active
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // Each light at its own place (`offset`), so the rail's lights can glide between column and row.
        ZStack(alignment: .topLeading) {
            light(.close, color: Color(red: 1, green: 0.373, blue: 0.341), symbol: "xmark", label: "Close") { window?.closeBehindDrawnLights() }
                .offset(at(0))
            light(.minimize, color: Color(red: 0.996, green: 0.737, blue: 0.180), symbol: "minus", label: "Minimize") { window?.minimizeBehindDrawnLights() }
                .offset(at(1))
            light(.zoom, color: Color(red: 0.157, green: 0.784, blue: 0.251), symbol: "arrow.up.left.and.arrow.down.right",
                  label: "Full Screen") { window?.toggleFullScreen(nil) }
                .offset(at(2))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func at(_ index: Int) -> CGSize {
        let point = model.offset(index, progress: model.progress)
        return CGSize(width: point.x, height: point.y)
    }

    private enum Kind { case close, minimize, zoom }

    private func light(_ kind: Kind, color: Color?, symbol: String?, label: String, action: (() -> Void)?) -> some View {
        let lit = (active == .key || active == .active || model.hovering) && color != nil
        return Button { action?() } label: {
            ZStack {
                // Inactive lights are solid, like macOS's: see-through, they showed whatever was behind them.
                Circle().fill(lit ? color! : Color(white: scheme == .dark ? 0.33 : 0.8))
                Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5)
                if model.hovering, let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: model.size * 0.5, weight: .bold))
                        .foregroundStyle(.black.opacity(0.55))
                }
            }
            .frame(width: model.size, height: model.size)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
        .accessibilityLabel(label)
    }
}

extension NSWindow {
    /// Closes the window while Ikago's own lights stand in for the system's (`performClose`, so it asks first as the
    /// system's Close does).
    func closeBehindDrawnLights() { withWindowButton(.closeButton) { performClose(nil) } }

    /// Minimizes the window while Ikago's own lights stand in for the system's.
    func minimizeBehindDrawnLights() { withWindowButton(.miniaturizeButton) { miniaturize(nil) } }

    /// AppKit ignores `performClose` and `miniaturize` while the window's own button is hidden or clear (as on the rail),
    /// so it is shown for the call and hidden again before anything draws.
    private func withWindowButton(_ type: NSWindow.ButtonType, _ action: () -> Void) {
        guard let button = standardWindowButton(type) else { return action() }
        let hidden = button.isHidden, alpha = button.alphaValue
        button.isHidden = false
        button.alphaValue = 1
        action()
        button.isHidden = hidden
        button.alphaValue = alpha
    }
}
