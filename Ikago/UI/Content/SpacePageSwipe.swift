import AppKit

/// The pages' half of a swipe between Spaces (`SpaceSwipe`): the pages' surface moves with the fingers, and the next Space's
/// page comes in beside it, live: its own view, lent by the window's pages (`WebContentViewController.lendPage`) and
/// placed one page over, so it has drawn by the time it is in sight (a page asleep wakes). It moves the surface's
/// sublayers (`sublayerTransform`), clipped to the page card, so WebKit and Chromium pages keep their size and never lay
/// out again. Once the window becomes that Space, the same view is the page it shows: nothing is swapped.
@MainActor
final class SpacePageSwipe {
    /// Between the page and the next one, so they read as two cards.
    static let gap: CGFloat = 12

    private weak var surface: NSView?
    private weak var content: WebContentViewController?
    /// Holds the next Space's page one page over, with that Space's page background behind it.
    private var holder: NSView?
    private weak var lent: NSView?
    private var step = 0
    private var wasClipped = false
    private var active = false

    init(surface: NSView, content: WebContentViewController) {
        self.surface = surface
        self.content = content
    }

    /// How far the pages travel for the next one to arrive.
    var travel: CGFloat { (surface?.bounds.width ?? 0) + Self.gap }

    /// The page `step` away (-1 left, +1 right): `tabID`'s, if that Space shows one.
    func show(step: Int, tabID: String?, dark: Bool) {
        guard let surface, let layer = surface.layer, step != self.step || holder == nil else { return }
        giveBack()
        self.step = step
        if !active { wasClipped = layer.masksToBounds; active = true }
        layer.masksToBounds = true
        let holder = NSView(frame: surface.bounds.offsetBy(dx: CGFloat(step) * travel, dy: 0))
        holder.wantsLayer = true
        // What a page shows before it has drawn anything (`WebContentViewController.reconcile`).
        holder.layer?.backgroundColor = (dark ? NSColor(hex: 0x1C1C1E) : .white).cgColor
        holder.layer?.cornerRadius = WebTabContainerView.cornerRadius
        holder.layer?.cornerCurve = .continuous
        holder.layer?.masksToBounds = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.addSubview(holder)
        CATransaction.commit()
        self.holder = holder
        if let tabID { lent = content?.lendPage(tabID, to: holder) }
    }

    /// The pages `share` of their travel from rest (negative: toward the next Space), at once.
    func move(share: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface?.layer?.sublayerTransform = CATransform3DMakeTranslation((share * travel).rounded(), 0, 0)
        CATransaction.commit()
    }

    /// The same, with `animation` (its timing; the values are filled in).
    func animate(to share: CGFloat, animation: CABasicAnimation) {
        guard let layer = surface?.layer else { return }
        let from = layer.presentation()?.sublayerTransform ?? layer.sublayerTransform
        let to = CATransform3DMakeTranslation((share * travel).rounded(), 0, 0)
        animation.fromValue = NSValue(caTransform3D: from)
        animation.toValue = NSValue(caTransform3D: to)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.sublayerTransform = to
        layer.add(animation, forKey: "spaceSwipe")
        CATransaction.commit()
    }

    /// Back to rest at once, in the same frame as the window's pages change: the lent page has just become the one the
    /// window shows (`landed`), or goes back where it was parked.
    func end(landed: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface?.layer?.removeAnimation(forKey: "spaceSwipe")
        surface?.layer?.sublayerTransform = CATransform3DIdentity
        if landed { lent = nil }
        giveBack()
        if active { surface?.layer?.masksToBounds = wasClipped; active = false }
        CATransaction.commit()
    }

    private func giveBack() {
        if let lent, lent.superview === holder { content?.parkLent(lent) }
        lent = nil
        holder?.removeFromSuperview()
        holder = nil
    }
}
