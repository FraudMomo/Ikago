import AppKit

/// The address of the link under the pointer, in a small pill over the page's bottom corner, as a browser's status
/// bubble behaves: it waits a moment before showing (sweeping across links doesn't flash it) and after the pointer leaves
/// a link (moving between links doesn't flicker); it starts at a third of the page's width and, kept on one link, widens
/// to the whole address; it never sits under the pointer, going to the other corner, or where the page is too narrow
/// for that, sinking below the page's edge. Long addresses keep their site whole and lose the middle of the rest.
/// Plain AppKit on the page's own host: hovering links never touches the SwiftUI shell, and the page keeps every click.
final class LinkStatusView: NSVisualEffectView {
    enum Corner { case leading, trailing }

    private let label = NSTextField(labelWithString: "")
    private weak var host: NSView?
    /// The address in full; the label shows it shortened to the pill's width.
    private var text = ""
    private var expanded = false
    private(set) var corner = Corner.leading
    /// How far the pill has sunk below the page's edge to keep out of the pointer's way.
    private(set) var sunk: CGFloat = 0
    private var pending: DispatchWorkItem?
    private var expanding: DispatchWorkItem?
    private var mouseMonitor: Any?

    private static let margin: CGFloat = 8
    private static let padding: CGFloat = 8
    private static let height: CGFloat = 22
    /// Around the pill, the pointer counts as on it: it moves before the pointer reaches it.
    private static let pointerReach: CGFloat = 20
    nonisolated(unsafe) static var showDelay = 0.08
    nonisolated(unsafe) static var hideDelay = 0.25
    nonisolated(unsafe) static var expandDelay = 1.6
    private static let font = NSFont.systemFont(ofSize: 11)

    /// Where the pointer is, in the host's coordinates. Checks put a pretend pointer here.
    var pointer: (NSView) -> NSPoint? = { host in
        guard let window = host.window else { return nil }
        return host.convert(window.mouseLocationOutsideOfEventStream, from: nil)
    }

    init() {
        super.init(frame: .zero)
        material = .menu
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = Radius.inner
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        alphaValue = 0
        isHidden = true
        label.font = Self.font
        label.textColor = .labelColor
        label.lineBreakMode = .byClipping
        label.maximumNumberOfLines = 1
        addSubview(label)
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The page keeps every click and move.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        super.updateLayer()
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopFollowingPointer() }
    }

    var isShowing: Bool { !isHidden && alphaValue > 0 }

    /// Shows `text` (nil: hides). Already showing, a new address replaces the old at once; from hidden it waits a moment.
    func show(_ text: String?, in host: NSView) {
        self.host = host
        pending?.cancel()
        guard let text, !text.isEmpty else {
            expanding?.cancel()
            later(Self.hideDelay) { [weak self] in self?.fade(to: 0) }
            return
        }
        if text != self.text {
            self.text = text
            expanded = false
            expanding?.cancel()
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.expand() } }
            expanding = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.expandDelay, execute: work)
        }
        if isShowing {
            place(animated: false)
        } else {
            later(Self.showDelay) { [weak self] in
                guard let self else { return }
                self.place(animated: false)
                self.fade(to: 1)
            }
        }
    }

    private func later(_ delay: Double, _ body: @escaping @MainActor () -> Void) {
        let work = DispatchWorkItem { MainActor.assumeIsolated { body() } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Kept on one link: the pill widens to show its whole address.
    private func expand() {
        guard isShowing, !expanded else { return }
        expanded = true
        place(animated: true)
    }

    /// Lays the pill out for the page's size, its address and the pointer.
    func place(animated: Bool) {
        guard let host else { return }
        let page = host.bounds
        let full = ceil(Self.width(of: text)) + Self.padding * 2
        // A third of a wide page; a narrower page (a split pane) gives it more of its width, up to 480 points.
        let standard = max((page.width / 3).rounded(), min(480, (page.width * 0.6).rounded()))
        let widest = max(80, page.width - Self.margin * 2)
        let width = min(full, expanded ? widest : min(standard, widest))
        // The corner away from the pointer, and where both are in its way, low enough to clear it.
        let pointer = self.pointer(host)
        func rect(_ corner: Corner) -> NSRect {
            let x = corner == .leading ? page.minX + Self.margin : page.maxX - Self.margin - width
            return NSRect(x: x, y: page.minY + Self.margin, width: width, height: Self.height)
        }
        func blocks(_ corner: Corner) -> Bool {
            guard let pointer else { return false }
            return rect(corner).insetBy(dx: -Self.pointerReach, dy: -Self.pointerReach).contains(pointer)
        }
        let previous = corner
        if !blocks(.leading) { corner = .leading } else if !blocks(.trailing) { corner = .trailing }
        var target = rect(corner)
        if let pointer, blocks(corner) {
            // Sinks as far as the pointer reaches into its room, out of sight at most (the page's host clips it).
            sunk = min(Self.height + Self.margin, max(0, target.maxY + Self.pointerReach - pointer.y))
        } else {
            sunk = 0
        }
        target.origin.y -= sunk
        let textWidth = width - Self.padding * 2
        let shown = Self.elided(text, to: textWidth)
        if label.stringValue != shown { label.stringValue = shown }
        let textHeight = ceil(label.intrinsicContentSize.height)
        let labelFrame = NSRect(x: Self.padding, y: ((Self.height - textHeight) / 2).rounded(), width: textWidth, height: textHeight)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated && !reduceMotion && previous == corner {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().frame = target
                label.animator().frame = labelFrame
            }
        } else {
            frame = target
            label.frame = labelFrame
        }
    }

    /// Fades in while rising a few points, and fades out in place. While shown it follows the pointer.
    private func fade(to alpha: CGFloat) {
        if alpha > 0 { isHidden = false; followPointer() } else { stopFollowingPointer() }
        guard alphaValue != alpha else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            alphaValue = alpha
            isHidden = alpha == 0
            return
        }
        let rest = frame.origin
        if alpha > 0, alphaValue == 0 { setFrameOrigin(NSPoint(x: rest.x, y: rest.y - 5)) }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = alpha > 0 ? 0.12 : 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            animator().alphaValue = alpha
            if alpha > 0 { animator().setFrameOrigin(rest) }
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { if let self, self.alphaValue == 0 { self.isHidden = true } }
        })
    }

    /// While the pill shows, the pointer moving within the page (on the same link, toward the pill) moves it aside.
    private func followPointer() {
        guard mouseMonitor == nil else { return }
        // Placed without animation: moved to the other corner, the pill shows there at once, never slides across the page.
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window === self.window, self.isShowing { self.place(animated: false) }
            }
            return event
        }
    }

    private func stopFollowingPointer() {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
    }

    // MARK: Shortening

    #if DEBUG
    /// Whether the pill shows `text` whole, for checks.
    func label(fits text: String) -> Bool { label.stringValue == text }
    #endif

    static func width(of text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    /// `text` shortened to `width`: whole if it fits; else its scheme and site whole and the end of the rest, with an
    /// ellipsis between; where even the site doesn't fit, both ends of the whole address.
    static func elided(_ text: String, to width: CGFloat) -> String {
        guard width > 0, Self.width(of: text) > width else { return text }
        let ellipsis = "…"
        let characters = Array(text)
        // The scheme and site: up to the first "/" after "://", or the whole address.
        var siteEnd = characters.count
        if let range = text.range(of: "://") {
            let afterScheme = text.distance(from: text.startIndex, to: range.upperBound)
            siteEnd = characters[afterScheme...].firstIndex(of: "/") ?? characters.count
        }
        let site = String(characters[..<siteEnd])
        let room = width - Self.width(of: site + ellipsis)
        if siteEnd < characters.count, room >= 40 {
            let rest = Array(characters[siteEnd...])
            let tail = longest(fitting: room, upTo: rest.count) { String(rest.suffix($0)) }
            return site + ellipsis + String(rest.suffix(tail))
        }
        // Both ends, the start a little longer.
        let kept = longest(fitting: width - Self.width(of: ellipsis), upTo: characters.count) { count in
            String(characters.prefix(count - count / 2)) + String(characters.suffix(count / 2))
        }
        return String(characters.prefix(kept - kept / 2)) + ellipsis + String(characters.suffix(kept / 2))
    }

    /// The most characters whose text (`make`) fits `width`, found by halving.
    private static func longest(fitting width: CGFloat, upTo most: Int, _ make: (Int) -> String) -> Int {
        var low = 0, high = most
        while low < high {
            let middle = (low + high + 1) / 2
            if Self.width(of: make(middle)) <= width { low = middle } else { high = middle - 1 }
        }
        return low
    }
}
