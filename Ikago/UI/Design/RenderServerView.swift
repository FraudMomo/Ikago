import AppKit

/// A view whose looks are a Core Animation animation that repeats forever (`RainbowFlow`, `AgentPulse`). The render server
/// does all of it: nothing in Ikago runs per frame and no SwiftUI view is evaluated again, which a SwiftUI
/// `repeatForever` does on every frame. Never use that for something that stays on screen. The animation is removed while
/// its window is hidden or covered, and while `animates` is off (Reduce Motion). Pointer events pass through it.
class RenderServerView: NSView {
    private var occlusion: NSObjectProtocol?
    var animates = true { didSet { if animates != oldValue { refresh() } } }

    /// Never takes a click or a hover from what is under it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        occlusion.map(NotificationCenter.default.removeObserver)
        occlusion = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    /// Whether the animation should be running now.
    var shouldRun: Bool { animates && bounds.width > 0 && window?.occlusionState.contains(.visible) == true }

    /// Whether the animation is running (checks).
    var isAnimating: Bool { false }

    /// Removes the animation, then adds it again when `shouldRun`.
    func refresh() {}
}
