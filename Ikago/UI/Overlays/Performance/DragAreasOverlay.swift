import AppKit

/// With Performance Stats on, the top of the window shows what moves it: empty chrome (`WindowDragArea`) in blue, the
/// page's own edge (`PageWindowGrab`) in orange, and in purple what macOS itself drags under the titlebar
/// (`TitlebarDragRegion`),
/// so the grab heights can be judged by eye. It finds them the way a press does, by hit-testing a grid of points twice a
/// second, and takes no clicks itself.
final class DragAreasOverlay: NSView {
    private weak var grab: PageWindowGrab?
    private var timer: Timer?
    private var chrome: [NSRect] = [], page: [NSRect] = [], system: [NSRect] = []
    /// How far down the window it looks, and the grid's cells.
    private static let depth: CGFloat = 80, cell = CGSize(width: 12, height: 1)

    init(grab: PageWindowGrab?) {
        self.grab = grab
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        timer = nil
        guard window != nil, let superview else { return }
        frame = superview.bounds
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.measure() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        measure()
    }

    private func measure() {
        guard let window, let root = window.contentView, let frameView = root.superview else { return }
        var chrome: [NSRect] = [], page: [NSRect] = [], macOS: [NSRect] = []
        let top = window.frame.height
        let region = TitlebarDragRegion(window: window)
        var y: CGFloat = 0
        while y < Self.depth {
            var x: CGFloat = 0
            while x < root.bounds.width {
                let location = NSPoint(x: x + Self.cell.width / 2, y: top - y - Self.cell.height / 2)
                let cell = NSRect(x: x, y: top - y - Self.cell.height, width: Self.cell.width, height: Self.cell.height)
                let hit = root.hitTest(frameView.convert(location, from: nil))
                if hit is WindowDragArea.DragView { chrome.append(cell) }
                else if grab?.onEdge(at: location) == true { page.append(cell) }
                else if region?.drags(at: location) == true { macOS.append(cell) }
                x += Self.cell.width
            }
            y += Self.cell.height
        }
        guard chrome != self.chrome || page != self.page || macOS != system else { return }
        self.chrome = chrome
        self.page = page
        system = macOS
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // Cells are measured in window coordinates; this view fills the content view.
        func local(_ rect: NSRect) -> NSRect { convert(rect, from: nil).intersection(bounds) }
        NSColor.systemBlue.withAlphaComponent(0.35).setFill()
        chrome.forEach { local($0).fill() }
        NSColor.systemOrange.withAlphaComponent(0.7).setFill()
        page.forEach { local($0).fill() }
        NSColor.systemPurple.withAlphaComponent(0.45).setFill()
        system.forEach { local($0).fill() }
    }

    override func removeFromSuperview() {
        timer?.invalidate()
        timer = nil
        super.removeFromSuperview()
    }
}

/// Where the window server moves the window by itself under the titlebar, without asking Ikago, as AppKit tells it: the
/// titlebar less what AppKit counts as taken there. A view counts over its frame when it refuses
/// (`mouseDownCanMoveWindow`), can take focus and handles its own presses, as WebKit's page view and
/// `IKCEFTitlebarGuard` do; nothing else Ikago draws does, so this asks AppKit instead of guessing. Nil when AppKit no
/// longer answers. Performance Stats and the checks only.
@MainActor
struct TitlebarDragRegion {
    /// From each row's bottom edge up to the next row, the spans taken (window coordinates); with no rows, all of `whole`.
    private let rows: [(y: CGFloat, spans: [ClosedRange<CGFloat>])]
    private let whole: NSRect
    private let titlebar: ClosedRange<CGFloat>

    init?(window: NSWindow) {
        // SPI: AppKit's region of what blocks the window server's drag, described as rows of spans.
        let selector = NSSelectorFromString("_regionForOpaqueViewsBlockingDraggableFrame:")
        guard window.responds(to: selector) else { return nil }
        typealias Call = @convention(c) (AnyObject, Selector, NSRect) -> Unmanaged<AnyObject>?
        let call = unsafeBitCast(window.method(for: selector), to: Call.self)
        guard let region = call(window, selector, NSRect(origin: .zero, size: window.frame.size))?.takeUnretainedValue() else { return nil }
        let lines = String(describing: region).split(separator: "\n")
        func numbers(_ text: Substring) -> [CGFloat] {
            text.split(whereSeparator: { !"-0123456789.".contains($0) }).compactMap { Double($0).map { CGFloat($0) } }
        }
        // "#<CGSRegion 0x… [x y w h]", then "y [a b] [c d]" rows.
        guard let header = lines.first, let open = header.lastIndex(of: "["), case let box = numbers(header[open...]), box.count == 4 else { return nil }
        whole = NSRect(x: box[0], y: box[1], width: box[2], height: box[3])
        rows = lines.dropFirst().compactMap { line in
            let values = numbers(line)
            guard let y = values.first else { return nil }
            let ends = Array(values.dropFirst())
            return (y, stride(from: 0, to: ends.count - 1, by: 2).map { ends[$0]...ends[$0 + 1] })
        }
        titlebar = window.contentLayoutRect.maxY...window.frame.height
    }

    /// Whether a press at `location` (window coordinates) moves the window there.
    func drags(at location: NSPoint) -> Bool {
        guard location.y > titlebar.lowerBound, location.y <= titlebar.upperBound else { return false }
        guard !rows.isEmpty else { return !whole.contains(location) }
        guard let row = rows.last(where: { $0.y <= location.y }) else { return true }
        return !row.spans.contains { $0.lowerBound <= location.x && location.x < $0.upperBound }
    }
}
