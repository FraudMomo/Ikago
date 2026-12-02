import AppKit
import QuartzCore
import SwiftUI

/// The sidebar sliding in or out of the window: one spring for the panel (`BrowserRootView`) and the traffic lights
/// that stand in its top row (`TrafficLightsMotion`), so they travel as one.
enum SidebarSlide {
    static let duration: Double = 0.24
    /// Every change of the docked sidebar takes it: showing, hiding, and changing form between the icon rail and the full
    /// sidebar, so all of them move alike.
    static let animation = Animation.spring(duration: duration, bounce: 0)
}

/// How the traffic lights follow the sidebar's panel when it docks, hides or peeks in: they slide with it and fade,
/// instead of jumping to their new place and fading there. Neither the system's buttons (`standardWindowButton`) nor
/// Ikago's own (`RailWindowControls`) are moved frame by frame: they take their final place at once, and a spring
/// on the layer carries what is drawn from the old place to it. The spring is SwiftUI's own (`Animation.spring` with no
/// bounce is a critically damped spring of period `duration`), so it runs in step with the panel's slide.
@MainActor
final class TrafficLightsMotion {
    enum Change { case none, arrives, leaves }
    /// The docked sidebar changed form: its lights glide into the full sidebar's row, or out of it into the rail's column.
    enum Form { case none, toRow, toColumn }

    /// What the panel that carries the lights does: how far it travels to leave the window and how long it takes.
    struct Panel { var travel: CGFloat; var arrives: Double; var leaves: Double }

    private var wasVisible: Bool?
    private var wasRail: Bool?
    /// The panel the lights were last shown with, which they leave with.
    private(set) var panel = Panel(travel: 0, arrives: SidebarSlide.duration, leaves: SidebarSlide.duration)
    /// Which leave may still remove Ikago's own lights: a newer change cancels the older one's removal.
    private var leaveToken = 0
    private(set) var isLeaving = false
    /// The window is leaving full screen: the system's lights stay unseen until it is back (`fadeIn`).
    var waitsForFullScreenExit = false

    /// The lights appear or go. Nothing moves for the first call after `reset`.
    func update(visible: Bool, panel current: Panel) -> Change {
        defer { wasVisible = visible; if visible { panel = current } }
        guard let before = wasVisible, before != visible else { return .none }
        return visible ? .arrives : .leaves
    }

    /// Whether the lights are now the rail's (`rail`) where they were the full sidebar's, or the other way round, while
    /// the docked sidebar stays (`docked`). Every placement tells it.
    func form(rail: Bool, docked: Bool) -> Form {
        defer { wasRail = rail }
        guard let before = wasRail, before != rail, docked,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return .none }
        return rail ? .toColumn : .toRow
    }

    /// Forgets what the lights last were: full screen changes the whole window, so the first placement after it is
    /// simply shown, not glided.
    func reset() {
        wasVisible = nil
        wasRail = nil
        cancelLeave()
    }

    /// The panel as it is now (a dragged sidebar width changes it), for the lights to leave with.
    func remember(_ current: Panel) { panel = current }

    /// Moves what is drawn of `view` along: it appears or leaves with the panel, or only comes from where it was
    /// (`shift`, its old place less its new one, in its superview's coordinates). The view's own state (alpha) is final
    /// at once. `completion` runs when a leave has finished.
    func animate(_ view: NSView, change: Change, shift: CGPoint, completion: (() -> Void)? = nil) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        view.wantsLayer = true
        guard let layer = view.layer else { completion?(); return }
        let shown = layer.presentation()?.opacity ?? layer.opacity
        let now = CGPoint(x: Self.translation(of: layer, "x"), y: Self.translation(of: layer, "y"))
        for key in [Self.slideX, Self.slideY, Self.fade] { layer.removeAnimation(forKey: key) }

        let target: Float = change == .leaves ? 0 : 1
        let duration = change == .leaves ? panel.leaves : panel.arrives
        // Timed from now, as the panel's SwiftUI spring is: the window commits these only once the main thread is free, and
        // the sidebar coming in keeps it busy for a few frames, so started at the commit the lights trailed the panel.
        let start = layer.convertTime(CACurrentMediaTime(), from: nil)
        CATransaction.begin()
        CATransaction.setCompletionBlock(completion)
        CATransaction.setDisableActions(true)
        view.alphaValue = CGFloat(target)
        if shown != target {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = shown
            fade.toValue = target
            fade.duration = reduceMotion ? 0.15 : duration * (change == .leaves ? 0.7 : 0.9)
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fade.beginTime = start
            fade.fillMode = .backwards
            layer.add(fade, forKey: Self.fade)
        }
        if !reduceMotion {
            let visibleNow = shown > 0.02
            // Where it is drawn now, from where the model will be: a view arriving from nothing starts outside the window.
            let from = change == .arrives && !visibleNow ? CGPoint(x: -panel.travel, y: shift.y)
                : CGPoint(x: shift.x + now.x, y: shift.y + now.y)
            let to = change == .leaves ? CGPoint(x: shift.x - panel.travel, y: shift.y) : .zero
            for (key, path, a, b) in [(Self.slideX, "transform.translation.x", from.x, to.x),
                                      (Self.slideY, "transform.translation.y", from.y, to.y)] where a != b {
                let spring = Self.spring(path, from: a, to: b, duration: duration)
                spring.beginTime = start
                spring.fillMode = .backwards
                layer.add(spring, forKey: key)
            }
        }
        CATransaction.commit()
    }

    /// A light that is shown appears where it is, from nothing: after full screen, whose exit it waited out unseen.
    func fadeIn(_ view: NSView) {
        guard view.alphaValue > 0, !view.isHidden else { return }
        view.wantsLayer = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = view.alphaValue
        fade.duration = 0.2
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        view.layer?.add(fade, forKey: Self.fade)
    }

    /// A fade or slide of `view`'s is still running.
    func isMoving(_ view: NSView) -> Bool {
        guard let layer = view.layer else { return false }
        return [Self.slideX, Self.slideY, Self.fade].contains { layer.animation(forKey: $0) != nil }
    }

    /// Gives Ikago's own lights a leave to finish before they go (`RailWindowControls.hide`).
    func beginLeave() -> Int { leaveToken += 1; isLeaving = true; return leaveToken }
    func endLeave(_ token: Int) -> Bool {
        guard token == leaveToken else { return false }
        isLeaving = false
        return true
    }
    func cancelLeave() { leaveToken += 1; isLeaving = false }

    private static let slideX = "ikago.lights.x", slideY = "ikago.lights.y", fade = "ikago.lights.fade"

    private static func translation(of layer: CALayer, _ axis: String) -> CGFloat {
        let source = layer.presentation() ?? layer
        return (source.value(forKeyPath: "transform.translation.\(axis)") as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
    }

    /// SwiftUI's `spring(duration:bounce: 0)`: period `duration`, critically damped.
    private static func spring(_ keyPath: String, from: CGFloat, to: CGFloat, duration: Double) -> CASpringAnimation {
        let spring = CASpringAnimation(keyPath: keyPath)
        spring.mass = 1
        spring.stiffness = pow(2 * Double.pi / duration, 2)
        spring.damping = 2 * spring.stiffness.squareRoot()
        spring.fromValue = from
        spring.toValue = to
        spring.isAdditive = true
        spring.duration = spring.settlingDuration
        return spring
    }
}
