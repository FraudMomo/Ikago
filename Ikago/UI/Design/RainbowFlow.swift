import AppKit
import SwiftUI

/// The Agents rainbow, flowing: the colors of `AgentsGradient` slide slowly along a shape, forever, for almost nothing.
/// A gradient layer three sweeps long is moved by two sweeps with one repeating Core Animation animation, so the render
/// server does all the work: nothing in Ikago runs per frame, and no SwiftUI view is evaluated again. It stops while
/// its window is hidden or covered, and with Reduce Motion it stays the still rainbow `AgentsGradient` draws.
///
/// It fills whatever it is given: clip or mask it to the shape, text or symbol that should wear the rainbow
/// (`rainbowInk()`), or blur the mask for a glow (`AgentsGlow`). Pointer events pass through it.
struct RainbowFlow: NSViewRepresentable {
    /// Also fades in and out slowly, as a glow breathes.
    var breathes = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> RainbowFlowView { RainbowFlowView() }
    func updateNSView(_ view: RainbowFlowView, context: Context) {
        view.breathes = breathes
        view.animates = !reduceMotion
    }
}

extension View {
    /// Draws this view (text, a symbol) in the flowing rainbow. In a picture (a drag's lifted row, which can't hold an
    /// AppKit view) it is the still rainbow.
    func rainbowInk() -> some View { modifier(RainbowInk()) }
}

private struct RainbowInk: ViewModifier {
    @Environment(\.drawsPicture) private var drawsPicture

    func body(content: Content) -> some View {
        if drawsPicture {
            content.foregroundStyle(AgentsGradient.linear)
        } else {
            content.opacity(0).overlay { RainbowFlow().mask(content) }
        }
    }
}

final class RainbowFlowView: RenderServerView {
    /// Seconds for the colors to go along one sweep and back. Slow enough to feel like a shimmer, not a movement.
    static let period: CFTimeInterval = 12

    private let sweeps = CAGradientLayer()
    var breathes = false { didSet { if breathes != oldValue { refresh() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        sweeps.anchorPoint = .zero
        sweeps.startPoint = CGPoint(x: 0, y: 0.5)
        sweeps.endPoint = CGPoint(x: 1, y: 0.5)
        sweeps.colors = AgentsGradient.flowColors
        layer?.addSublayer(sweeps)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isAnimating: Bool { sweeps.animation(forKey: "flow") != nil }

    override func layout() {
        super.layout()
        // The gradient is three sweeps long; the view shows one.
        let width = bounds.width
        guard sweeps.bounds.size != CGSize(width: width * 3, height: bounds.height) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sweeps.bounds = CGRect(x: 0, y: 0, width: width * 3, height: bounds.height)
        sweeps.position = .zero
        CATransaction.commit()
        refresh()
    }

    override func refresh() {
        sweeps.removeAnimation(forKey: "flow")
        sweeps.removeAnimation(forKey: "breathe")
        guard shouldRun else { return }
        let flow = CABasicAnimation(keyPath: "position.x")
        flow.fromValue = 0
        flow.toValue = -2 * bounds.width
        flow.duration = Self.period
        flow.repeatCount = .infinity
        flow.timingFunction = CAMediaTimingFunction(name: .linear)
        // 30 fps is plenty for a slow drift, and half the render server's work.
        flow.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30)
        // Every rainbow starts at the same point of the period, wherever and whenever it appears, so they flow as one.
        flow.timeOffset = CACurrentMediaTime().truncatingRemainder(dividingBy: Self.period)
        sweeps.add(flow, forKey: "flow")
        guard breathes else { return }
        let breathe = CABasicAnimation(keyPath: "opacity")
        breathe.fromValue = 0.45
        breathe.toValue = 1
        breathe.duration = 4.5
        breathe.autoreverses = true
        breathe.repeatCount = .infinity
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breathe.preferredFrameRateRange = flow.preferredFrameRateRange
        sweeps.add(breathe, forKey: "breathe")
    }
}
