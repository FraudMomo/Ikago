import SwiftUI

/// Scrolls a vertical scroll view while something dragged inside it is held near its top or bottom edge, faster the
/// closer it gets, so a drag can reach a place out of sight. Attach it with `dragAutoscroll`, then feed it the pointer.
@MainActor @Observable
final class DragAutoscroll {
    fileprivate var position = ScrollPosition()
    @ObservationIgnored private var offset: CGFloat = 0
    @ObservationIgnored private var range: ClosedRange<CGFloat> = 0...0
    @ObservationIgnored private var height: CGFloat = 0
    @ObservationIgnored private var speed: CGFloat = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var scrolled: ((CGFloat) -> Void)?

    /// How near an edge scrolling starts, and its speed at the edge itself, in points a frame.
    private static let edge: CGFloat = 56
    private static let fastest: CGFloat = 16

    /// The pointer is `y` points below the top of the visible area. Near an edge the view scrolls, and `scrolled` hears
    /// each step, so what is dragged can stay under the pointer.
    func follow(_ y: CGFloat, scrolled: @escaping (CGFloat) -> Void) {
        self.scrolled = scrolled
        let depth = y < Self.edge ? y - Self.edge : y > height - Self.edge ? y - (height - Self.edge) : 0
        speed = min(max(depth / Self.edge, -1.5), 1.5) * Self.fastest
        if speed == 0 { timer?.invalidate(); timer = nil; return }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        speed = 0
        scrolled = nil
    }

    private func step() {
        let next = min(max(offset + speed, range.lowerBound), range.upperBound)
        let delta = next - offset
        guard delta != 0 else { return }
        offset = next
        position.scrollTo(y: next)
        scrolled?(delta)
    }

    /// Offsets as `scrollTo(y:)` takes them: from the top of the content, without the insets the window adds above it
    /// (its toolbar), which the measured offset includes.
    fileprivate func measured(_ geometry: ScrollGeometry) {
        let insets = geometry.contentInsets.top + geometry.contentInsets.bottom
        offset = geometry.contentOffset.y + geometry.contentInsets.top
        height = geometry.containerSize.height
        range = 0...max(0, geometry.contentSize.height + insets - geometry.containerSize.height)
    }
}

extension View {
    /// Lets `autoscroll` scroll this scroll view (none: nothing changes).
    func dragAutoscroll(_ autoscroll: DragAutoscroll?) -> some View { modifier(DragAutoscrolling(autoscroll: autoscroll)) }
}

private struct DragAutoscrolling: ViewModifier {
    let autoscroll: DragAutoscroll?

    func body(content: Content) -> some View {
        if let autoscroll {
            content.modifier(Scrolling(autoscroll: autoscroll))
        } else {
            content
        }
    }

    private struct Scrolling: ViewModifier {
        @Bindable var autoscroll: DragAutoscroll

        func body(content: Content) -> some View {
            content
                .scrollPosition($autoscroll.position)
                .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, geometry in autoscroll.measured(geometry) }
        }
    }
}
