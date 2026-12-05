import AppKit
import SwiftUI

/// Hosts the shared content view (every tab's page) in the SwiftUI shell.
///
/// When the chrome around the page animates (the sidebar in Full, Icons or Hidden, the page assistant opening, the
/// address bar moving above the page), SwiftUI resizes this host on every frame. Passing that on made each page lay
/// itself out about 60 times a second (measured: the page process at 37–50% CPU for the whole animation), and a
/// Chromium page must never be resized frame by frame anyway: its layers drift (measured: after each animated move of
/// the address bar, Chromium's content layer was taller than its view by a growing amount, 13, 22, 35, 44 pt, and the
/// page's top was cut by that much). So while the host animates, the page keeps one size and the host clips it. It
/// keeps its place at the host's leading and top edges, as live layout would put it, so it moves with the host's edge
/// and nothing jumps. A page that will grow takes its final size at once and the edge uncovers the rest; a page that
/// will shrink keeps its size and the edge covers the rest, and takes its final size, in place, as the animation ends.
/// One resize either way, per direction.
struct ContentHost: View {
    let view: NSView
    let state: BrowserState
    /// Everything around the page, from the final layout: the width of the sidebar, the window's margins and the page
    /// assistant, and the height of the bars above the page and the margins. A change of it is the size the host is
    /// about to gain or lose.
    var chrome: CGSize = .zero
    /// The hover sidebar's trailing edge in window coordinates.
    var coveredLeadingEdge: CGFloat? = nil
    @State private var link = HostLink()

    final class HostLink { weak var container: ContentContainerView? }

    var body: some View {
        HostView(view: view, chrome: chrome, coveredLeadingEdge: coveredLeadingEdge, link: link)
            // Runs as the change begins, with the transaction that will animate it, and so can ask to hear when that ends.
            .transaction(value: chrome) { transaction in
                guard let container = link.container else { return }
                let animated = transaction.animation != nil && !transaction.disablesAnimations
                let hold = container.change(chrome: chrome, animated: animated,
                                            radius: state.pageCornerRadius, squareTop: state.pageTopIsSquare)
                if let hold {
                    transaction.addAnimationCompletion(criteria: .removed) { MainActor.assumeIsolated { container.animationEnded(hold) } }
                }
            }
    }

    private struct HostView: FillingViewRepresentable {
        let view: NSView
        let chrome: CGSize
        let coveredLeadingEdge: CGFloat?
        let link: HostLink

        func makeNSView(context: Context) -> ContentContainerView {
            let container = ContentContainerView()
            container.chrome = chrome
            link.container = container
            attach(to: container)
            return container
        }

        /// There is one host, so it always holds the page; reattach in case anything else borrowed the view.
        func updateNSView(_ container: ContentContainerView, context: Context) { attach(to: container) }

        private func attach(to container: ContentContainerView) {
            // A representable must own its wrapper. Returning the shared content view directly
            // lets an outgoing SwiftUI layout keep resizing it after a floating/docked switch.
            container.attach(view, coveredLeadingEdge: coveredLeadingEdge)
        }
    }
}

/// The page's host view: fills the page to its bounds, except while the chrome around it animates (`holdPage`).
final class ContentContainerView: NSView {
    private weak var content: NSView?
    // AppKit clips subviews' tracking to this frame, even when layers can still draw outside it. Move only the
    // tracking edge: the page's window position and size stay fixed, and frosted chrome can sample its pixels.
    private let viewport = NSView()
    private var coveredLeadingEdge: CGFloat?

    override init(frame: NSRect) {
        super.init(frame: frame)
        viewport.autoresizesSubviews = false
        viewport.clipsToBounds = false
        addSubview(viewport)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func attach(_ view: NSView, coveredLeadingEdge: CGFloat?) {
        if view.superview !== viewport {
            view.removeFromSuperview()
            viewport.addSubview(view)
        }
        content = view
        self.coveredLeadingEdge = coveredLeadingEdge
        place()
    }

    /// The page's size while the host animates; nil when it simply fills the host.
    private var heldSize: CGSize?
    /// The size the host is animating to; nil at rest.
    private var destination: CGSize?
    /// Which hold is the latest: an animation's end releases its own hold only.
    private var holds = 0
    /// The latest hold's animation has completed (the host may not have its final width yet).
    private var animationEnded = false
    #if DEBUG
    /// Times the page was given a new size (`AnimationProbe`); autoresizing ones while not held aren't counted.
    static var resizes = 0
    #endif

    /// The chrome around the page as of the last change.
    var chrome: CGSize = .zero

    /// The chrome around the page changed to `chrome`. If the host animates to its new size, the page is held and the
    /// hold's number is returned: its animation's end releases it (`animationEnded`).
    func change(chrome new: CGSize, animated: Bool, radius: CGFloat, squareTop: Bool) -> Int? {
        let sizeChange = CGSize(width: chrome.width - new.width, height: chrome.height - new.height)
        chrome = new
        // A hold whose animation ended without the host reaching its size (the window was resized meanwhile) is stale.
        if animationEnded { releasePage() }
        guard animated, bounds.width > 0, bounds.height > 0 else {
            releasePage()
            return nil
        }
        return holdPage(sizeChange: sizeChange, radius: radius, squareTop: squareTop)
    }

    /// Keeps the page at one size while the host changes size by `sizeChange`; returns the hold's number.
    private func holdPage(sizeChange: CGSize, radius: CGFloat, squareTop: Bool) -> Int {
        // Where the host is going, also when this change interrupts another one on its way.
        let from = destination ?? bounds.size
        let target = CGSize(width: from.width + sizeChange.width, height: from.height + sizeChange.height)
        destination = target
        // Never smaller than it is (a page about to shrink keeps its size until the end), never larger than needed.
        let held = heldSize ?? bounds.size
        heldSize = CGSize(width: max(target.width, held.width).rounded(), height: max(target.height, held.height).rounded())
        // Clip to the page card's own shape, so the edge the sidebar crosses stays rounded.
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        layer?.maskedCorners = squareTop ? [.layerMinXMinYCorner, .layerMaxXMinYCorner] : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        place()
        holds += 1
        animationEnded = false
        return holds
    }

    /// The animation of hold number `hold` has completed. SwiftUI says so shortly before it lays the host out at its final
    /// size, and the page takes that size in the layout that brings it: releasing sooner would resize it again.
    func animationEnded(_ hold: Int) {
        guard hold == holds else { return }
        animationEnded = true
        releaseIfArrived()
    }

    private func releaseIfArrived() {
        guard animationEnded, let destination, abs(bounds.width - destination.width) < 0.01,
              abs(bounds.height - destination.height) < 0.01 else { return }
        releasePage()
    }

    /// The page fills the host again, at the host's width.
    func releasePage() {
        guard heldSize != nil else { return }
        heldSize = nil
        destination = nil
        animationEnded = false
        layer?.masksToBounds = false
        layer?.cornerRadius = 0
        place()
    }

    /// After the hold's animation ended, the next size the host takes is final: the one the animation brings, or the
    /// window's own if it was resized meanwhile (the destination is then never reached, and the page would stay held).
    override func resizeSubviews(withOldSize oldSize: NSSize) {
        if animationEnded { releasePage() } else { place() }
    }

    /// The window being resized by hand sets the host's size, not an animation.
    override func viewWillStartLiveResize() {
        super.viewWillStartLiveResize()
        releasePage()
    }

    override func layout() {
        super.layout()
        place()
    }

    func place() {
        guard let content else { return }
        let inset = coveredLeadingEdge.map { edge in
            min(bounds.width, max(0, convert(NSPoint(x: edge, y: 0), from: nil).x - bounds.minX))
        } ?? 0
        let exposed = NSRect(x: bounds.minX + inset, y: bounds.minY, width: bounds.width - inset, height: bounds.height)
        if viewport.frame != exposed { viewport.frame = exposed }

        // From the host's top edge, as live layout would put it. Only the viewport moves when the sidebar covers it.
        let size = heldSize ?? bounds.size
        let frame = NSRect(x: -inset, y: bounds.height - size.height, width: size.width, height: size.height)
        if content.frame != frame {
            #if DEBUG
            if content.frame.size != frame.size { Self.resizes += 1 }
            #endif
            content.frame = frame
        }
    }
}
