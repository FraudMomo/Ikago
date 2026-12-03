import AppKit
import SwiftUI
import WebKit

/// Per-site and per-Space engines (`SiteEngines`): a tab reopens a page in the engine its site uses. The page it leaves stays parked
/// (muted, detached) so Back returns to it, and a small badge shows the engine that took over.
struct EngineHandoff {
    /// The page before the last switch, and the one Back left (for Forward).
    var previous: WebTab?
    var next: WebTab?
    /// Memory pressure can discard a safe parked page without losing the cross-engine Back/Forward destination.
    var previousDestination: (url: String, engine: BrowserEngine)?
    var nextDestination: (url: String, engine: BrowserEngine)?
    /// Recent switches: a redirect loop between sites on different engines must not bounce forever.
    var recent: [Date] = []
    /// What the current page itself reports.
    var pageCanGoBack = false
    var pageCanGoForward = false
    /// Saved Back addresses a page couldn't restore itself (Chromium), newest last (`TabController+History`).
    var restoredBack: [String] = []

    mutating func allowsAnother() -> Bool {
        recent = recent.filter { $0 > Date().addingTimeInterval(-10) }
        return recent.count < 4
    }
}

extension TabController {
    /// The engine a page at `url` should open in for this tab.
    func targetEngine(for url: String) -> BrowserEngine {
        if url.lowercased().hasPrefix("webkit-extension:"), BrowserRuntime.runs(.webkit) { return .webkit }
        guard let state = browserState else { return BrowserRuntime.engine }
        let spaceEngine = state.spaces.first { $0.id == tab.spaceID }?.engine
        return SiteEngines.engine(for: url, preferences: state.browserPreferences, spaceEngine: spaceEngine, isPrivate: isPrivate)
    }

    func makePage(_ engine: BrowserEngine, extensionContext: WKWebExtensionContext?) throws -> WebTab {
        if engine == .chromium { return try CEFWebTab(profileID: profileID) }
        return extensionContext?.webViewConfiguration.map(WebKitTab.init(configuration:)) ?? WebKitTab(profileID: profileID)
    }

    // MARK: WebTabDelegate

    func webTab(_ page: WebTab, handsOff url: URL, method: String) -> Bool {
        // Popups keep their engine: window.opener (sign-in windows) only works within one engine. Form posts can't be replayed.
        // Only websites switch: about:blank, data:, blob: and files stay with the page that opened them.
        guard page === self.page, !isPopup, method == "GET" || method == "HEAD", Self.isWebsite(url.absoluteString) else { return false }
        let target = targetEngine(for: url.absoluteString)
        guard target != page.engine, handoff.allowsAnother() else { return false }
        DispatchQueue.main.async { [weak self] in self?.switchEngine(to: target, url: url.absoluteString) }
        return true
    }

    func webTab(_ page: WebTab, usesOtherEngine url: URL) -> Bool {
        Self.isWebsite(url.absoluteString) && targetEngine(for: url.absoluteString) != page.engine
    }

    /// A Chromium page found media it can't play: suggest WebKit for the site. Popups keep their engine (`window.opener`).
    func webTab(_ page: WebTab, foundUnplayableMedia kind: UnplayableMedia) {
        guard page === self.page, page.engine == .chromium, !isPopup, let state, state.webApp == nil else { return }
        state.reportUnplayableMedia(tabID: tab.id, url: tab.url, kind: kind)
    }

    /// The suggestion's Open in WebKit: this tab only, with the site's sign-ins following first.
    func openInWebKit() {
        let url = tab.url, site = BrowserState.siteForRule(url), profile = profileID, signedIn = !isPrivate
        Task { @MainActor [weak self] in
            if signedIn, let site { await EngineCookieSync.siteOpensOnce(site, in: .webkit, profile: profile) }
            self?.switchEngine(to: .webkit, url: url)
        }
    }

    static func isWebsite(_ url: String) -> Bool {
        ["http", "https"].contains(URL(string: url)?.scheme?.lowercased() ?? "")
    }

    // MARK: Switching

    /// Reopens `url` in `engine`, parking the current page for Back.
    func switchEngine(to engine: BrowserEngine, url: String) {
        guard let current = page, !isClosing, current.engine != engine else { return }
        let fresh: WebTab
        do { fresh = try makePage(engine, extensionContext: nil) } catch { return showError(error.localizedDescription) }
        handoff.recent.append(Date())
        handoff.previous?.tearDown()
        handoff.next?.tearDown()
        handoff.next = nil
        handoff.previousDestination = nil; handoff.nextDestination = nil
        park(current)
        handoff.previous = current
        handoff.pageCanGoBack = false
        handoff.pageCanGoForward = false
        attach(fresh)
        fresh.load(url)
        showEngineBadge(engine)
    }

    /// Back: within the page, else to the page before the last engine switch.
    func goBack() {
        if goBackThroughRestored() { return }
        if handoff.pageCanGoBack || (handoff.previous == nil && handoff.previousDestination == nil) { page?.goBack(); return }
        swapParked(back: true)
    }

    func goForward() {
        if handoff.pageCanGoForward || (handoff.next == nil && handoff.nextDestination == nil) { page?.goForward(); return }
        swapParked(back: false)
    }

    private func swapParked(back: Bool) {
        guard let current = page else { return }
        let destination = back ? handoff.previousDestination : handoff.nextDestination
        let retained = back ? handoff.previous : handoff.next
        guard let target = retained ?? destination.flatMap({ try? makePage($0.engine, extensionContext: nil) }) else { return }
        park(current)
        if back { handoff.previous = nil; handoff.next = current } else { handoff.next = nil; handoff.previous = current }
        handoff.previousDestination = nil; handoff.nextDestination = nil
        attach(target)
        if retained == nil, let destination { target.load(destination.url) }
        target.setMuted(tab.isMuted)
        // The parked page's own history is unknown until it reports again.
        handoff.pageCanGoBack = false
        handoff.pageCanGoForward = false
        tab.url = retained == nil ? (destination?.url ?? target.currentURL) : target.currentURL
        tab.isLoading = target.isLoading
        refreshHistoryButtons()
        if current.engine != target.engine { showEngineBadge(target.engine) }
    }

    private func park(_ page: WebTab) {
        page.delegate = nil
        page.setMuted(true)
        page.pauseForHistory()
        page.stopCapture()
        page.contentView.removeFromSuperview()
        page.visibilityChanged()
    }

    func refreshHistoryButtons() {
        tab.canGoBack = handoff.pageCanGoBack || handoff.previous != nil || handoff.previousDestination != nil || !handoff.restoredBack.isEmpty
        tab.canGoForward = handoff.pageCanGoForward || handoff.next != nil || handoff.nextDestination != nil
    }

    /// Hibernating or closing: parked pages go too.
    func tearDownParked() {
        handoff.previous?.tearDown()
        handoff.next?.tearDown()
        handoff = EngineHandoff()
    }

    // MARK: Badge

    func showEngineBadge(_ engine: BrowserEngine) {
        engineBadge?.removeFromSuperview()
        guard let state = browserState else { return }
        let badge = PassThroughHostingView(rootView: EngineBadge(engine: engine, palette: state.palette))
        badge.sizingOptions = [.intrinsicContentSize]
        let size = badge.fittingSize
        badge.frame = NSRect(x: 12, y: hostView.pageFrame.maxY - size.height - 12, width: size.width, height: size.height)
        badge.autoresizingMask = [.minYMargin, .maxXMargin]
        badge.setAccessibilityLabel("Opened in \(engine.title)")
        hostView.addSubview(badge, positioned: .above, relativeTo: nil)
        engineBadge = badge
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        badge.alphaValue = reduceMotion ? 1 : 0
        if !reduceMotion { NSAnimationContext.runAnimationGroup { $0.duration = 0.15; badge.animator().alphaValue = 1 } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self, weak badge] in
            guard let badge else { return }
            let remove: @MainActor () -> Void = { [weak self] in
                badge.removeFromSuperview()
                if self?.engineBadge === badge { self?.engineBadge = nil }
            }
            if reduceMotion { return remove() }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; badge.animator().alphaValue = 0 },
                                                 completionHandler: { MainActor.assumeIsolated { remove() } })
        }
    }
}

/// Shows the badge without taking clicks from the page under it.
private final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The engine that just took over a tab: its logo and name, briefly, over the page's top-left corner.
private struct EngineBadge: View {
    let engine: BrowserEngine
    let palette: Palette

    var body: some View {
        HStack(spacing: 6) {
            EngineLogo(engine: engine, size: 14)
            Text(engine.title).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.text)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .surface(Capsule(), palette)
        .padding(4)  // room for the surface's shadow
        .allowsHitTesting(false)
    }
}
