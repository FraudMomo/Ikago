import AppKit
import PDFKit
import WebKit
import IKCEFBridge

@MainActor
final class CEFWebTab: WebTab {
    let page: IKCEFPage
    private let dock: DevToolsDock
    var engine: BrowserEngine { .chromium }
    var contentView: NSView { page }
    weak var delegate: WebTabDelegate?
    private(set) var currentURL = "about:blank"
    var isLoading: Bool { page.loading }
    var isAudible = false
    var playback = MediaPlaybackState()
    var lastMediaReports: [[String: Any]] = []
    var cameraActive = false
    var microphoneActive = false
    var isMuted: Bool { page.audioMuted }
    var documentGeneration = 0
    /// The person typed into this document (`TypedInput`): it keeps the tab awake.
    var hasTypedInput = false
    private var title = ""
    private var printing: Task<Void, Never>?
    var isTornDown = false
    let profileID: String
    var stateTask: Task<Void, Never>?
    var pageStateContexts: Set<Int> = []
    var pageStateRoot: Int?
    var pageFrameReports: [Int: [String: Any]] = [:]
    /// Each page-state context's count of Picture in Picture requests the page made itself.
    var pagePictureInPictureCounts: [Int: Int] = [:]
    var stateScriptInstalls = 0
    var nativeVideoRequested = false
    /// The document that already reported media Chromium can't play (`UnplayableMedia`): once per document.
    var unplayableMediaGeneration = -1
    /// Last theme color reported by the document observer.
    var lastPolledThemeColor: NSColor?
    /// The "ikago-browser" isolated world of the current document, reused by `evaluate`.
    var browserWorld: (generation: Int, context: Int)?
    /// Whether this document has the password key, and its isolated world.
    var passwordKeyState = PasswordKeyState()
    private var externalLinks = ExternalLinkOpener()
    /// H.264/AAC videos Chromium can't play, played by macOS over the page.
    lazy var nativeVideo = NativeVideoOverlay(tab: self)
    /// "Add to Ikago" on the Chrome Web Store.
    private lazy var storeBridge = ChromiumStoreBridge(tab: self)
    /// A page's element fullscreen (YouTube's fullscreen button).
    private lazy var fullscreen = ChromiumFullscreen(page: page)
    /// Whether the page has been on screen yet (`visibilityChanged`).
    private var hasBeenShown = false
    /// Picture in Picture in Ikago's own floating panel (`ChromiumPictureInPicture`).
    lazy var floatingVideo: ChromiumPictureInPicture = {
        let pip = ChromiumPictureInPicture(page: page)
        pip.togglePlayback = { [weak self] in
            guard let self else { return }
            Task { @MainActor in await self.controlMedia(self.playback.playing ? .pause : .play) }
        }
        return pip
    }()
    var zoomLevel: Double {
        get { page.zoomLevel }
        set { page.zoomLevel = min(9, max(-7, newValue)) }
    }
    var isInspectorVisible: Bool { page.devToolsVisible }
    #if DEBUG
    var dockForChecks: DevToolsDock { dock }
    #endif
    var isElementFullscreen: Bool { fullscreen.isActive }
    func exitElementFullscreen() { page.exitFullscreen() }
    init(profileID: String, adopting: IKCEFPage? = nil) throws {
        self.profileID = profileID
        try CEFSessions.prepare(profileID)
        page = try adopting ?? IKCEFPage.make(profile: profileID)
        dock = DevToolsDock(page: page)
        page.devToolsWindowHandler = { [weak self] window in self?.dock.attach(window) }
        if !page.ready { page.documentStartScript = MediaTranslation.documentStartScript }
        dock.close = { [weak page] in page?.toggleDevTools() }
        dock.isAway = { [weak self] in self.map { $0.fullscreen.isActive || $0.floatingVideo.isActive } ?? false }
        page.eventHandler = { [weak self] name, payload in
            MainActor.assumeIsolated { self?.receive(name, payload) }
        }
        page.mediaPermissionHandler = { [weak self] native in
            MainActor.assumeIsolated {
                guard let self, !self.isTornDown, let delegate = self.delegate else { native.resolve(false); return }
                var kinds: PermissionRequest.Kinds = []
                if native.camera { kinds.insert(.camera) }
                if native.microphone { kinds.insert(.microphone) }
                let request = PermissionRequest(origin: native.origin, kinds: kinds) { decision in
                    native.resolve(decision == .grant)
                }
                native.cancellationHandler = { [weak request] in
                    MainActor.assumeIsolated { request?.invalidate() }
                }
                delegate.webTab(self, requestsPermission: request)
            }
        }
        // Every other permission (location, clipboard, MIDI, …) through the same prompt; bits Ikago doesn't know deny.
        page.permissionPromptHandler = { [weak self] native in
            MainActor.assumeIsolated {
                guard let self, !self.isTornDown, let delegate = self.delegate,
                      let kinds = PermissionRequest.Kinds.chromium(native.permissions) else { native.resolve(false); return }
                let request = PermissionRequest(origin: native.origin, kinds: kinds) { decision in
                    native.resolve(decision == .grant)
                }
                native.cancellationHandler = { [weak request] in
                    MainActor.assumeIsolated { request?.invalidate() }
                }
                delegate.webTab(self, requestsPermission: request)
            }
        }
        page.externalLinkHandler = { [weak self] url, host in
            Task { @MainActor [weak self] in
                guard let self, !self.isTornDown else { return }
                await self.externalLinks.open(url, sourceHost: host, in: self.page.window)
            }
        }
        page.navigationHandler = { [weak self] url, method in
            MainActor.assumeIsolated {
                guard let self else { return false }
                if self.delegate?.webTab(self, blocksUnsafeNavigation: url) == true { return false }
                if self.delegate?.webTab(self, handsOff: url, method: method) == true { return false }
                guard BrowserSecurity.shared.requiresHTTPS(url) else { return true }
                if method == "GET", let secure = BrowserSecurity.secureURL(url) {
                    self.delegate?.webTab(self, willUpgradeToHTTPS: url)
                    // Skip the upgrade if something else navigated the page meanwhile.
                    let generation = self.documentGeneration
                    DispatchQueue.main.async { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self, !self.isTornDown, self.documentGeneration == generation else { return }
                            self.load(secure.absoluteString)
                        }
                    }
                } else { self.delegate?.webTab(self, didFailLoad: "HTTPS-only mode blocked an insecure form submission.", url: url.absoluteString) }
                return false
            }
        }
        page.downloadGateHandler = { [weak self] _, download, reply in
            MainActor.assumeIsolated {
                guard let self, let delegate = self.delegate else { return reply(false) }
                Task { @MainActor in reply(await delegate.webTab(self, mayDownload: URL(string: download))) }
            }
        }
        page.signInHandler = { [weak self] host, port, realm, proxy, secure, failures, reply in
            MainActor.assumeIsolated {
                guard let self else { return reply(nil, nil) }
                let request = SiteSignInPrompt.Request(host: host, port: port, realm: realm, proxy: proxy, secure: secure, failures: failures)
                Task { @MainActor in
                    let answer = await SiteSignInPrompt.ask(request, on: self.page.window)
                    reply(answer?.user, answer?.password)
                }
            }
        }
        page.peekHandler = { [weak self] url, trigger in
            MainActor.assumeIsolated {
                guard let self, let delegate = self.delegate else { return false }
                return delegate.webTab(self, peeks: url, trigger: trigger == 0 ? .shiftClick : trigger == 1 ? .newTabLink : .link)
            }
        }
        page.newTabHandler = { [weak self] url, background in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.delegate?.webTab(self, openInNewTab: url.absoluteString, background: background)
            }
        }
        page.popupHandler = { [weak self] native, url, background in
            MainActor.assumeIsolated {
                guard let self, let delegate = self.delegate,
                      let child = try? CEFWebTab(profileID: self.profileID, adopting: native) else { return false }
                let accepted = delegate.webTab(self, adoptCEFPopup: child, url: url, background: background)
                if !accepted { child.tearDown() }
                return accepted
            }
        }
        setDeveloperTools(WebProfiles.developerTools)
        observePageState()
    }
    func load(_ url: String) { documentGeneration += 1; page.loadURL(url) }
    func visibilityChanged() {
        guard !isTornDown else { return }
        nativeVideo.visibilityChanged()
        // The first time a page shows (a link's new tab, adopted while out of sight), Chromium may not have painted at
        // the real size yet and the tab stayed blank until reloaded in the other engine: give it a fresh resize.
        if !hasBeenShown, isPageShown {
            hasBeenShown = true
            DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.page.refit() } }
        }
    }
    func goBack() { page.goBack() }
    func goForward() { page.goForward() }
    func reload() { page.reloadIgnoringCache(false) }
    func reloadIgnoringCache() { page.reloadIgnoringCache(true) }
    func stopLoading() { page.stopLoading() }
    func focus() { page.focus() }
    func tearDown() {
        guard !isTornDown else { return }
        PageLifetimeCanary.shared.retire(self)
        isTornDown = true; documentGeneration += 1
        stateTask?.cancel(); stateTask = nil
        removePasswordMonitor()
        nativeVideo.tearDown()
        storeBridge.tearDown()
        fullscreen.tearDown()
        floatingVideo.tearDown()
        delegate = nil
        page.eventHandler = nil; page.externalLinkHandler = nil; page.popupHandler = nil; page.newTabHandler = nil; page.peekHandler = nil; page.navigationHandler = nil; page.downloadGateHandler = nil; page.signInHandler = nil
        page.mediaPermissionHandler = nil
        // The page on screen owns any Chromium dialog over its window (a Sign in); it goes first. Sleeping tabs aren't.
        if let window = page.window, !page.isHiddenOrHasHiddenAncestor { ChromiumWindowGuard.closeDialogs(on: window) }
        page.close(); page.removeFromSuperview()
    }
    /// After full screen comes or goes (see `IKCEFPage.refitPage`).
    func refitPage() { page.refit() }
    func find(_ text: String, forward: Bool, matchCase: Bool) { page.findText(text, forward: forward, matchCase: matchCase) }
    func clearFindSelection() { page.clearFind() }
    func stopCapture(camera: Bool, microphone: Bool) {
        if (camera && cameraActive) || (microphone && microphoneActive) { page.stopCaptureAndReload() }
    }
    // CEF exposes playback mute, but no public per-device capture mute API.
    // The CEF capture menu offers the explicit stop-and-reload action instead.
    func setCaptureMuted(_ muted: Bool, microphone: Bool) { }
    func setMuted(_ muted: Bool) {
        page.audioMuted = muted
        nativeVideo.setTabMuted(muted)
        updatePlayback(lastMediaReports)
    }
    /// Ikago's own print sheet on the tab's window, with macOS's preview, from Chromium's paginated print of the page
    /// (print styles and backgrounds). A print the page starts itself (`window.print()`) gets macOS's print panel from
    /// Chromium, which can't attach it to a window.
    func printPage() {
        guard printing == nil else { return }
        printing = Task { @MainActor [weak self] in
            defer { self?.printing = nil }
            guard let self, let data = try? await self.exportPage(.pdf), let document = PDFDocument(data: data),
                  let window = self.page.window, window.attachedSheet == nil,
                  let operation = document.printOperation(for: NSPrintInfo.shared, scalingMode: .pageScaleDownToFit, autoRotate: true)
            else { return NSSound.beep() }
            operation.jobTitle = self.title.isEmpty ? (URL(string: self.currentURL)?.host() ?? "") : self.title
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        }
    }
    func setDeveloperTools(_ enabled: Bool) { page.setDeveloperToolsEnabled(enabled) }
    func toggleInspector() { page.toggleDevTools() }
    private func receive(_ name: String, _ payload: [AnyHashable: Any]) {
        guard !isTornDown else { return }
        let text = payload["value"] as? String ?? ""
        switch name {
        case "document": observePageState()
        case "pageState": receivePageState(payload)
        case "navigation": documentGeneration += 1
        case "capture":
            cameraActive = payload["camera"] as? Bool ?? false
            microphoneActive = payload["microphone"] as? Bool ?? false
            reportMedia()
        case "contextAction":
            // The menu sends its text as "text" (other events use "value"); reading "value" left every action empty.
            let action = payload["action"] as? String ?? "", text = payload["text"] as? String ?? text
            if action == "peek" { delegate?.webTab(self, perform: .peek(text)) }
            else if action == "private" { delegate?.webTab(self, perform: .privateLink(text)) }
            else if action == "search" { delegate?.webTab(self, perform: .search(text)) }
            else if action == "video" { delegate?.webTab(self, perform: .pictureInPicture(text)) }
            else if action == "translate" { delegate?.webTab(self, perform: .translate) }
            else if action == "save" { delegate?.webTab(self, perform: .savePage) }
        case "title": title = text; delegate?.webTab(self, didChangeTitle: text)
        case "status": delegate?.webTab(self, didHoverLink: text.isEmpty ? nil : text)
        case "fullscreen":
            let on = payload["value"] as? Bool ?? false
            if !floatingVideo.pageChanged(fullscreen: on) { fullscreen.pageChanged(fullscreen: on) }
        case "url": currentURL = text; delegate?.webTab(self, didChangeURL: text); storeBridge.pageChanged()
        case "commit":
            documentGeneration += 1; currentURL = text; hasTypedInput = false
            stateTask?.cancel()
            pageStateContexts.removeAll(); pageFrameReports.removeAll(); pagePictureInPictureCounts.removeAll(); pageStateRoot = nil
            nativeVideoRequested = false
            updatePlayback([])
            observePageState()
            injectPasswordKey()
            nativeVideo.documentChanged()
            delegate?.webTab(self, didChangeSecureContent: false)
            delegate?.webTab(self, didCommit: text)
        case "progress": delegate?.webTab(self, didChangeProgress: payload["value"] as? Double ?? 0)
        case "loading":
            if !page.loading { injectPasswordKey(); nativeVideo.inject(); storeBridge.pageChanged() }
            delegate?.webTab(self, didChangeLoading: page.loading, canGoBack: page.canGoBack, canGoForward: page.canGoForward)
        case "favicon": pickFavicon(fallback: URL(string: text))
        case "security": delegate?.webTab(self, didChangeSecureContent: payload["value"] as? Bool ?? false)
        case "theme":
            let argb = (payload["value"] as? NSNumber)?.uint32Value ?? 0
            delegate?.webTab(self, didChangeThemeColor: NSColor(srgbRed: Double((argb >> 16) & 255)/255,
                green: Double((argb >> 8) & 255)/255, blue: Double(argb & 255)/255, alpha: Double(argb >> 24)/255))
        case "failure": delegate?.webTab(self, didFailLoad: "The page could not load (CEF error \(payload["code"] ?? 0)).", url: payload["url"] as? String)
        case "find":
            let total = payload["count"] as? Int, active = payload["active"] as? Int
            delegate?.webTab(self, didFind: FindResult(found: payload["found"] as? Bool ?? false, total: total,
                                                       active: active.flatMap { $0 > 0 ? $0 : nil }))
        case "closed": delegate?.webTabDidClose(self)
        case "crash":
            passwordKeyState.context = nil; passwordKeyState.injectedGeneration = -1; passwordKeyState.frames = [:]
            delegate?.webTab(self, didFailLoad: "The Chromium page process stopped. Reload to try again.", url: currentURL)
        default: break
        }
    }
}
