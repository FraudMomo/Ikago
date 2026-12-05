import AppKit

/// View ▸ Performance Stats: frames per second, CPU and memory in a small card at the window's bottom-right corner.
///
/// Plain layer-backed AppKit with no blur, redrawn once a second, so showing it adds next to nothing to what it measures.
/// Frames are counted on the main thread by a display link: the rate drops and the slowest frame grows whenever the main
/// thread is too busy to serve the display, which is what choppy scrolling and animation are.
final class PerformanceOverlay: NSView {
    private let label = NSTextField(labelWithString: "")
    private var subscription: UUID?
    private var link: CADisplayLink?
    private var frames = 0
    private var windowStart: CFTimeInterval = 0
    private var lastFrame: CFTimeInterval = 0
    private var longest: CFTimeInterval = 0
    private var frameText = "– fps"
    private var sample = PerformanceSample()
    /// Only grows while shown, so the card doesn't twitch as digits change.
    private var width: CGFloat = 0
    private static let margin: CGFloat = 10
    private static let padding = CGSize(width: 12, height: 9)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Radius.control
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        label.textColor = .labelColor
        label.maximumNumberOfLines = 3
        addSubview(label)
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Clicks and scrolling go to whatever is underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.94).cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        if let subscription { PerformanceMonitor.shared.unsubscribe(subscription) }; subscription = nil
        NotificationCenter.default.removeObserver(self)
        guard window != nil, let superview else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(place), name: NSView.frameDidChangeNotification, object: superview)
        let link = displayLink(target: self, selector: #selector(frame(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        subscription = PerformanceMonitor.shared.subscribe { [weak self] in
            self?.sample = $0
            self?.render()
        }
        render()
    }

    @objc private func frame(_ link: CADisplayLink) {
        let now = link.timestamp
        if lastFrame > 0 { longest = max(longest, now - lastFrame) }
        lastFrame = now
        frames += 1
        if windowStart == 0 { windowStart = now; frames = 0; return }
        guard now - windowStart >= 1 else { return }
        frameText = "\(Int((Double(frames) / (now - windowStart)).rounded())) fps · slowest \(Int((longest * 1000).rounded())) ms"
        windowStart = now
        frames = 0
        longest = 0
        render()
    }

    private func render() {
        let engines = [PerformanceOwner.app, .webkit, .chromium].compactMap { owner -> String? in
            guard owner == .app || sample.rows.contains(where: { $0.owner == owner }) else { return nil }
            return "\(owner == .app ? "App" : owner.rawValue) \(PerformanceSample.bytes(sample.memory(for: owner)))"
        }.joined(separator: " · ")
        let text = [frameText,
                    "CPU \(Int(sample.cpu.rounded()))% · \(PerformanceSample.bytes(sample.memory)) · \(sample.processes) processes",
                    engines].joined(separator: "\n")
        guard label.stringValue != text else { return }
        label.stringValue = text
        place()
    }

    @objc private func place() {
        guard let superview else { return }
        // Each line's own width: a multi-line label's intrinsic width is the first line's, which cut the longer ones.
        let font = label.font ?? .systemFont(ofSize: 11)
        let lines = label.stringValue.components(separatedBy: "\n")
        let widest = lines.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let size = CGSize(width: ceil(widest) + 4, height: label.intrinsicContentSize.height)
        width = min(superview.bounds.width - Self.margin * 2, max(width, size.width + Self.padding.width * 2))
        let height = ceil(size.height) + Self.padding.height * 2
        let y = superview.isFlipped ? superview.bounds.height - height - Self.margin : Self.margin
        frame = NSRect(x: superview.bounds.width - width - Self.margin, y: y, width: width, height: height)
        label.frame = NSRect(x: Self.padding.width, y: Self.padding.height, width: width - Self.padding.width * 2, height: ceil(size.height))
    }
}

extension BrowserWindowController {
    static let performanceStatsKey = "showPerformanceStats"

    private var performanceOverlay: PerformanceOverlay? {
        window?.contentView?.subviews.lazy.compactMap { $0 as? PerformanceOverlay }.first
    }

    var showsPerformanceStats: Bool { performanceOverlay != nil }

    @objc func togglePerformanceStats(_ sender: Any?) {
        let show = !showsPerformanceStats
        if !WebProfiles.isTestMode { UserDefaults.standard.set(show, forKey: Self.performanceStatsKey) }
        setPerformanceStats(show)
    }

    /// New windows follow the saved choice. Check runs never show it.
    func restorePerformanceStats() {
        guard ProcessInfo.processInfo.environment["IKAGO_TEST_MODE"] == nil else { return }
        setPerformanceStats(UserDefaults.standard.bool(forKey: Self.performanceStatsKey))
    }

    private func setPerformanceStats(_ show: Bool) {
        if !show { performanceOverlay?.removeFromSuperview(); return }
        guard performanceOverlay == nil, let content = window?.contentView else { return }
        content.addSubview(PerformanceOverlay(), positioned: .above, relativeTo: nil)
    }
}
