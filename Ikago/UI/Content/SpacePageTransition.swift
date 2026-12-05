import AppKit

/// Moving to another Space, its page slides in from the side the Space lies on as the last one's leaves, the way the
/// sidebar's list moves under a swipe, so the page and the sidebar travel together. A Core Animation push on the pages'
/// surface: it moves what the window server draws, so WebKit and Chromium pages keep their size and never lay out again,
/// and it is clipped to the page card so nothing slides over the sidebar. Under Reduce Motion the pages cross-fade.
@MainActor
enum SpacePageTransition {
    static let duration: CFTimeInterval = 0.32

    /// Call just before the surface shows the new Space's pages, in the same update.
    static func add(to surface: NSView, forward: Bool) {
        guard let layer = surface.layer else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let transition = CATransition()
        transition.type = reduceMotion ? .fade : .push
        transition.subtype = forward ? .fromRight : .fromLeft
        transition.duration = reduceMotion ? 0.15 : duration
        transition.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
        let clipped = layer.masksToBounds
        layer.masksToBounds = true
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak layer] in
            // Another transition may have started meanwhile; it put the clip on again and will take it off itself.
            if layer?.animation(forKey: "spacePage") == nil { layer?.masksToBounds = clipped }
        }
        layer.add(transition, forKey: "spacePage")
        CATransaction.commit()
    }
}
