import AppKit

/// Where the window server moves the window by itself under the titlebar, without asking Ikago, as AppKit tells it: the
/// titlebar less what AppKit counts as taken there. A view counts over its frame when it refuses
/// (`mouseDownCanMoveWindow`), can take focus and handles its own presses, as WebKit's page view and
/// `IKCEFTitlebarGuard` do; nothing else Ikago draws does, so this asks AppKit instead of guessing. Nil when AppKit no
/// longer answers. The checks only.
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
