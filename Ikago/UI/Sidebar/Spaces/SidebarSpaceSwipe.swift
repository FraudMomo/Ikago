import AppKit
import IKCEFBridge
import SwiftUI
import WebKit

/// Marks where a two-finger swipe between Spaces may start: the full sidebar, the rail, and their copies the hover effects
/// show. It only marks: the gesture itself is the window's (`SpaceSwipeGesture`), so a swipe carries on when the view it
/// started over goes away (Magnify's copy of the rail closes as the swipe starts; a layout or hover mode changes).
struct SidebarSpaceSwipe: NSViewRepresentable {
    let swipe: SpaceSwipe

    func makeNSView(context: Context) -> SidebarSpaceSwipeView {
        let view = SidebarSpaceSwipeView()
        view.gesture = swipe.gesture
        return view
    }

    func updateNSView(_ view: SidebarSpaceSwipeView, context: Context) {
        view.gesture = swipe.gesture
    }
}

@MainActor
final class SidebarSpaceSwipeView: NSView {
    weak var gesture: SpaceSwipeGesture? {
        didSet { if gesture !== oldValue { oldValue?.areas.remove(self); if window != nil { gesture?.areas.add(self) } } }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { gesture?.areas.add(self) } else { gesture?.areas.remove(self) }
    }

    /// `location` (in `target`) is over this sidebar while it is on screen, and not over a page drawn above it (a hidden
    /// sidebar's page, a peek).
    func startsHere(at location: NSPoint, in target: NSWindow) -> Bool {
        guard let window, target === window, !isHiddenOrHasHiddenAncestor, alphaValue > 0,
              bounds.contains(convert(location, from: nil)) else { return false }
        var view = window.contentView?.superview?.hitTest(location) ?? window.contentView?.hitTest(location)
        while let current = view {
            if current is WKWebView || current is IKCEFPage { return false }
            view = current.superview
        }
        return true
    }
}

/// The window's two-finger swipe between Spaces: watches horizontal scroll gestures that start over a sidebar
/// (`SidebarSpaceSwipeView`) in the window or its child windows (Magnify's overlay), without becoming an event target,
/// and hands them to `SpaceSwipe`, which moves the Space's list with the fingers. A page's own sideways swipe is left
/// alone. One per window, so nothing a sidebar view does (going, being rebuilt) can lose a swipe under way.
@MainActor
final class SpaceSwipeGesture {
    /// Where a swipe may start.
    let areas = NSHashTable<SidebarSpaceSwipeView>.weakObjects()
    private weak var swipe: SpaceSwipe?
    private weak var window: NSWindow?
    /// The fingers move this far before the swipe starts following them, then the list moves from rest (no jump).
    private static let slop: CGFloat = 10
    private var monitor: Any?
    /// The gesture was recognised as horizontal: it belongs to the swipe until its momentum ends.
    private var horizontal = false
    /// The fingers lifted and the swipe was decided; momentum events that follow are swallowed.
    private var settled = false
    private var distance: CGFloat = 0
    /// How far the fingers have gone sideways and up or down before the gesture is decided.
    private var across: CGFloat = 0
    private var along: CGFloat = 0
    /// Movement it takes to decide, and how much more sideways than up or down a swipe must be: a scroll down the tab
    /// list that drifts sideways stays a scroll.
    private static let decide: CGFloat = 14
    private static let sideways: CGFloat = 2.2
    /// Where the list is, in the fingers' terms: it follows them point for point up to `fastestFollow` points per second,
    /// never faster. A fast flick's scroll amounts are sped up by the system, so following them as they came carried
    /// the list the whole way before the fingers lifted, and the Space changed at once with nothing left to move.
    private var shown: CGFloat = 0
    private var lastTime: TimeInterval = 0
    static let fastestFollow: CGFloat = 2000
    /// Recent finger positions (time, distance) for the release speed.
    private var samples: [(time: TimeInterval, distance: CGFloat)] = []
    /// The current gesture began over a sidebar; every other gesture (a page's own sideways swipe) is left alone.
    private var tracking = false

    /// Starts watching `window`'s scroll gestures for `swipe`.
    func attach(to window: NSWindow, swipe: SpaceSwipe) {
        self.window = window
        self.swipe = swipe
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            guard let target = event.window else { return event }
            return self.handle(event, in: target, at: event.locationInWindow)
        }
    }

    #if DEBUG
    /// How far the list was taken by the last gesture's fingers.
    var followedForCheck: CGFloat { followed }

    /// An event made for a check, which AppKit gives no window (its location is on the screen): `target` is the window
    /// the window server would have sent it to.
    func handleForCheck(_ event: NSEvent, in target: NSWindow) {
        _ = handle(event, in: target, at: target.convertPoint(fromScreen: event.locationInWindow))
    }
    #endif

    /// The window is closing.
    func detach() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent, in target: NSWindow, at location: NSPoint) -> NSEvent? {
        guard let window, target === window || target.parent === window else { return event }
        if event.phase.contains(.began) {
            // A new gesture starts only over a sidebar; one already claimed keeps going wherever the pointer drifts.
            horizontal = false
            settled = false
            distance = 0
            shown = 0
            lastTime = event.timestamp
            across = 0
            along = 0
            samples = []
            tracking = swipe?.isBusy == false && areas.allObjects.contains { $0.startsHere(at: location, in: target) }
        }
        // Mice and plain wheels have no phases: leave them to the list.
        guard tracking, event.hasPreciseScrollingDeltas else { return event }

        if !horizontal {
            guard event.phase != [], !settled else { return event }
            let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
            across += abs(dx)
            along += abs(dy)
            distance += dx
            record(event)
            // Decided once per gesture, on its first few points: sideways enough is a swipe for the rest of it; anything
            // else is the list's scroll until the fingers lift, however it drifts.
            if across + along >= Self.decide {
                guard across > along * Self.sideways, abs(distance) >= Self.slop, swipe?.begin() == true else {
                    tracking = false
                    return event
                }
                horizontal = true
                shown = 0
                lastTime = event.timestamp
                follow()
                return nil
            }
            return abs(dy) >= abs(dx) ? event : nil
        }

        if !settled, event.momentumPhase == [] {
            let dx = event.scrollingDeltaX
            distance += dx
            let elapsed = min(0.05, max(1 / 240, event.timestamp - lastTime))
            lastTime = event.timestamp
            shown += max(-Self.fastestFollow * elapsed, min(Self.fastestFollow * elapsed, dx))
            record(event)
            follow()
            if event.phase.contains(.ended) { swipe?.end(distance: followed, velocity: velocity); settled = true }
            if event.phase.contains(.cancelled) { swipe?.cancel(); settled = true }
        }
        if event.momentumPhase.contains(.ended) || (settled && event.momentumPhase == [] && event.phase.contains(.ended)) {
            horizontal = false
        }
        return nil
    }

    private func record(_ event: NSEvent) {
        samples.append((event.timestamp, distance))
        samples.removeAll { event.timestamp - $0.time > 0.08 }
    }

    /// The fingers' speed over the last few events, in points per second (0 when they had stopped before lifting).
    private var velocity: CGFloat {
        guard let first = samples.first, let last = samples.last, last.time - first.time > 0.004 else { return 0 }
        return (last.distance - first.distance) / CGFloat(last.time - first.time)
    }

    /// How far the list has been taken since the swipe started following the fingers (from rest: no jump).
    private var followed: CGFloat { shown }

    /// The list under the fingers, point for point.
    private func follow() {
        swipe?.track(distance: followed)
    }
}
