import AppKit
import WebKit

extension TabController {
    // MARK: WebTabDelegate — window services
    func webTab(_ page: WebTab, adoptCEFPopup child: CEFWebTab, url: String, background: Bool) -> Bool {
        host?.tabController(self, adoptCEFPopup: child, url: url, background: background) ?? false
    }
    func webTab(_ page: WebTab, didChangeThemeColor color: NSColor?) {
        if tab.themeColor != color { tab.themeColor = color }
    }
    func webTab(_ page: WebTab, didChangeSecureContent secure: Bool) {
        if tab.hasOnlySecureContent != secure { tab.hasOnlySecureContent = secure }
    }
    func webTab(_ page: WebTab, didDropFiles urls: [URL]) {
        (host as? BrowserCommands)?.openDroppedFiles(urls)
    }
    func webTab(_ page: WebTab, popupWith configuration: WKWebViewConfiguration, url: String,
                background: Bool) -> WKWebView? {
        host?.tabController(self, popupWith: configuration, url: url, background: background)
    }
    func webTab(_ page: WebTab, navigateToExtension url: String) { load(url) }
    func webTab(_ page: WebTab, openInNewTab url: String, background: Bool) {
        host?.tabController(self, openInNewTab: url, background: background)
    }
    func webTab(_ page: WebTab, requestsPermission request: PermissionRequest) {
        if let host { host.tabController(self, requestsPermission: request) } else { request.resolve(.deny) }
    }
    func webTab(_ page: WebTab, notification json: String) {
        guard page === self.page else { return }
        WebNotifications.shared.receive(json, from: self)
    }
    func webTab(_ page: WebTab, didFind result: FindResult) {
        host?.tabController(self, didFind: result)
    }
}

// MARK: Status bar

extension TabController {
    func webTab(_ page: WebTab, didHoverLink url: String?) {
        guard page === self.page else { return }
        showLinkStatus(url)
    }

    /// Shows the hovered link's address over a bottom corner of the page, out of the pointer's way; nil hides it.
    func showLinkStatus(_ url: String?) {
        guard url != nil || linkStatus != nil else { return }
        let view = linkStatus ?? LinkStatusView()
        linkStatus = view
        if view.superview !== hostView || hostView.subviews.last !== view {
            hostView.addSubview(view, positioned: .above, relativeTo: nil)
        }
        view.show(url.map(Self.statusText), in: hostView)
    }

    /// Find in page's tick marks (`FindTicksView`); empty hides them.
    func showFindTicks(_ ticks: [Double], active: Double?) {
        guard !ticks.isEmpty || findTicks != nil else { return }
        let view = findTicks ?? FindTicksView()
        findTicks = view
        if view.superview !== hostView || hostView.subviews.last !== view {
            hostView.addSubview(view, positioned: .above, relativeTo: nil)
        }
        view.show(ticks, active: active, in: hostView)
    }

    /// The address exactly as the page gave it (never decoded: decoded text could imitate another address).
    static func statusText(_ url: String) -> String { String(url.prefix(512)) }
}

extension TabController {
    /// The tab is moving to another window: hands over its live page (still loaded, with its history and state) and
    /// retires this controller without touching the tab, which the other window's controller now owns.
    /// `inWindow`: the page stays where it is until its new tab's view takes it (a kept Peek), and the caller removes
    /// this controller's view afterwards. A Chromium page that leaves the window rebuilds its drawing layers, and they
    /// came back a point off its view.
    func releasePage(inWindow: Bool = false) -> WebTab? {
        isClosing = true
        let released = page
        released?.endPictureInPicture()
        released?.delegate = nil
        if !inWindow { released?.contentView.removeFromSuperview() }
        page = nil
        tearDownParked()
        linkStatus?.removeFromSuperview()
        findTicks?.removeFromSuperview()
        if !inWindow { hostView.removeFromSuperview() }
        return released
    }
}
