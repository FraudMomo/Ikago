import AppKit

/// The window's backdrop, under the whole shell. With the frosted sidebar it is the one frosted layer everything sits on:
/// macOS's behind-window blur (the sidebar material, vibrant, so the desktop really shows through) under a light wash of
/// the Space color. The sidebar, rail and tab row draw no material of their own on top, so nothing stacks into a flatter,
/// greyer look. Otherwise it is a solid Space color and blurs nothing.
final class WindowBackgroundView: NSView {
    private let frost = NSVisualEffectView()
    private let tint = NSView()
    weak var shell: NSView?

    /// How much of the Space color lies over the blur. Low enough that the desktop's own colors come through.
    static let frostTint: CGFloat = 0.14

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        frost.material = .sidebar
        frost.blendingMode = .behindWindow
        frost.state = .followsWindowActiveState
        frost.isHidden = true
        tint.wantsLayer = true
        addSubview(frost)
        addSubview(tint)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// `animated: false` puts the colors on at once (a swipe between Spaces has already blended them in).
    func apply(_ palette: Palette, translucentSidebar: Bool = false, animated: Bool = true) {
        appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
        let translucent = translucentSidebar && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        // Vibrant appearances are the see-through versions of the material; the plain ones are nearly opaque. Only the
        // blur view gets one, so the shell's own controls keep the window's appearance. It follows the Space's color, not
        // the mode: a white Space in dark mode is light frost under dark ink, not dark frost with a faint white wash.
        frost.appearance = NSAppearance(named: palette.surfaceIsDark ? .vibrantDark : .vibrantLight)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.35)
        CATransaction.setDisableActions(!animated)
        // Hidden, the blur costs nothing: WindowServer would otherwise redo it for the whole window whenever anything
        // behind or inside it changes, for a backdrop no one sees.
        frost.isHidden = !translucent
        tint.layer?.backgroundColor = palette.nsTint.withAlphaComponent(translucent ? Self.frostTint : 1).cgColor
        CATransaction.commit()
    }

    /// The color between two Spaces' while a swipe moves from one to the other (`SpaceSwipe`): with
    /// `animation` (its keyPath and timing; the colors are filled in), else at once.
    func blendTint(_ color: NSColor, translucentSidebar: Bool, animation: CABasicAnimation? = nil) {
        let translucent = translucentSidebar && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        guard let layer = tint.layer else { return }
        let to = color.withAlphaComponent(translucent ? Self.frostTint : 1).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let animation {
            animation.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
            animation.toValue = to
            layer.add(animation, forKey: "blendTint")
        } else {
            layer.removeAnimation(forKey: "blendTint")
        }
        layer.backgroundColor = to
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        shell?.frame = bounds
        frost.frame = bounds
        tint.frame = bounds
    }
}
