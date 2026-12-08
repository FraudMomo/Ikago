import AppKit
import WebKit

/// One page: a WKWebView plus the state and commands the browser needs from it.
/// Navigation, UI and download handling live in WebKitTab+Delegates.swift.
@MainActor
final class WebKitTab: NSObject, WebTab {
    var engine: BrowserEngine { .webkit }
    var contentView: NSView { webView }
    let webView: WKWebView
    weak var delegate: WebTabDelegate?
    var externalLinks = ExternalLinkOpener()
    var httpsUpgradeAttempts = 0
    /// Dialog throttling and crash-loop state (WebKitTab+Safety.swift); reset on each page commit.
    var dialogsShown = 0
    var dialogsBlocked = false
    var lastCrash: Date?
    /// The person typed into this document (`TypedInput`): it keeps the tab awake.
    var hasTypedInput = false
    private var observations: [NSKeyValueObservation] = []
    private struct LoadingState: Equatable { var isLoading, canGoBack, canGoForward: Bool }
    private var reportedLoading: LoadingState?
    private(set) var isMuted = false
    /// Latest audible report per document (the media script's own key), with the frame to mute.
    var audibleFrames: [String: (audible: Bool, frame: WKFrameInfo, playback: MediaPlaybackState)] = [:]
    private(set) var isAudible = false
    /// WebKit's own audible flag (`PlayingAudioObserver`), for sound the media script can't see.
    private var audioObserver: PlayingAudioObserver?
    private var nativeAudible = false

    /// A fresh page in `profileID`'s storage.
    convenience init(profileID: String) {
        self.init(configuration: WebProfiles.configuration(for: profileID))
    }

    /// A page for an existing configuration (popups must use WebKit's).
    init(configuration: WKWebViewConfiguration) {
        MediaPictureInPicture.allow(in: configuration.preferences)
        let view = FileDropWebView(frame: .zero, configuration: configuration)
        webView = view
        super.init()
        view.onFiles = { [weak self] urls in
            guard let self else { return }
            self.delegate?.webTab(self, didDropFiles: urls)
        }
        view.onNotification = { [weak self] json in
            guard let self else { return }
            self.delegate?.webTab(self, notification: json)
        }
        view.pageAction = { [weak self] action in
            guard let self else { return }
            self.delegate?.webTab(self, perform: action)
        }
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        setDeveloperTools(WebProfiles.developerTools)
        webView.autoresizingMask = [.width, .height]
        observe()
        audioObserver = PlayingAudioObserver(webView) { [weak self] playing in
            guard let self, self.nativeAudible != playing else { return }
            self.nativeAudible = playing
            self.reportMedia()
        }
        MediaMonitor.shared.register(self)
        LinkHoverMonitor.shared.register(self)
        BrowserSecurity.shared.register(self)
    }

    private func observe() {
        func on<V>(_ path: KeyPath<WKWebView, V>, _ body: @escaping @MainActor (WebKitTab) -> Void) {
            observations.append(webView.observe(path, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { if let self { body(self) } }  // WKWebView KVO fires on main
            })
        }
        on(\.title) { $0.delegate?.webTab($0, didChangeTitle: $0.webView.title ?? "") }
        on(\.url) { $0.delegate?.webTab($0, didChangeURL: $0.currentURL) }
        on(\.estimatedProgress) { $0.delegate?.webTab($0, didChangeProgress: $0.webView.estimatedProgress) }
        on(\.themeColor) { $0.delegate?.webTab($0, didChangeThemeColor: $0.webView.themeColor) }
        on(\.hasOnlySecureContent) { $0.delegate?.webTab($0, didChangeSecureContent: $0.webView.hasOnlySecureContent) }
        on(\.isLoading) { $0.reportLoading() }
        on(\.canGoBack) { $0.reportLoading() }
        on(\.canGoForward) { $0.reportLoading() }
        on(\.cameraCaptureState) { $0.reportMedia() }
        on(\.microphoneCaptureState) { $0.reportMedia() }
    }

    // MARK: Media state

    func frameReportedAudio(_ audible: Bool, playback: MediaPlaybackState, frame: WKFrameInfo, document: String) {
        audibleFrames[document] = (audible, frame, playback)
        if isMuted { applyMute() }
        reportMedia()
    }

    /// A document went away (navigated, closed or its frame removed): its media went with it.
    func documentGone(_ document: String) {
        guard audibleFrames.removeValue(forKey: document) != nil else { return }
        reportMedia()
    }

    /// A new page in the main frame: its old frames are gone.
    func resetMedia() {
        audibleFrames.removeAll()
        reportMedia()
    }

    private func reportMedia() {
        // WebKit's own flag is what Safari's speaker follows, and it turns off when the sound stops whatever the page's
        // scripts last said; the media script only stands in without it. A muted tab silences its media elements,
        // not Web Audio, so WebKit's flag counts only while unmuted.
        isAudible = audioObserver != nil ? nativeAudible && !isMuted : audibleFrames.values.contains { $0.audible }
        var playback = audibleFrames.values.first { $0.playback.available && $0.playback.playing }?.playback
            ?? audibleFrames.values.first { $0.playback.available }?.playback ?? MediaPlaybackState()
        playback.hasVideo = audibleFrames.values.contains { $0.playback.available && $0.playback.hasVideo }
        delegate?.webTab(self, didChangePlayback: playback)
        delegate?.webTab(self, didChangeMedia: isAudible, camera: webView.cameraCaptureState,
                         microphone: webView.microphoneCaptureState)
    }

    /// One report per change: isLoading, canGoBack and canGoForward often change together, and each
    /// report reaches the extensions.
    func reportLoading() {
        guard let delegate else { return }
        let current = LoadingState(isLoading: webView.isLoading, canGoBack: webView.canGoBack, canGoForward: webView.canGoForward)
        guard current != reportedLoading else { return }
        reportedLoading = current
        delegate.webTab(self, didChangeLoading: current.isLoading, canGoBack: current.canGoBack, canGoForward: current.canGoForward)
    }

    var currentURL: String { webView.url?.absoluteString ?? "" }
    var isLoading: Bool { webView.isLoading }

    // MARK: Navigation

    func load(_ url: String) {
        httpsUpgradeAttempts = 0
        guard let target = URL(string: url) else { return }
        if target.isFileURL {
            guard AddressResolver.isLocalFileURL(url) else { return }
            // Permit sibling styles, scripts and images without granting the whole disk.
            webView.loadFileURL(target, allowingReadAccessTo: target.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: target))
        }
    }
    func goBack() { webView.goBack() }
    func goForward() { webView.goForward() }
    func reload() { webView.reload() }
    func reloadIgnoringCache() { webView.reloadFromOrigin() }
    func stopLoading() { webView.stopLoading() }

    func focus() { webView.window?.makeFirstResponder(webView) }

    /// Removes the view and stops all work. The page is gone after this.
    func tearDown() {
        PageLifetimeCanary.shared.retire(self)
        observations.removeAll()
        audioObserver?.stop(); audioObserver = nil
        // Detaching a web view doesn't end its page: anything still holding it (an extension's tab
        // reference, a pending callback) would keep the camera and microphone open. Release them now.
        stopCapture()
        webView.pauseAllMediaPlayback { }
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
    }

    // MARK: Zoom (level 0 = 100%, each step ×1.2)

    var zoomLevel: Double {
        get { log(webView.pageZoom) / log(1.2) }
        set { webView.pageZoom = pow(1.2, newValue) }
    }

    // MARK: Find

    func find(_ text: String, forward: Bool, matchCase: Bool) {
        let config = WKFindConfiguration()
        config.backwards = !forward
        config.caseSensitive = matchCase
        config.wraps = true
        webView.find(text, configuration: config) { [weak self] result in
            guard let self else { return }
            self.delegate?.webTab(self, didFind: FindResult(found: result.matchFound))
        }
    }

    func clearFindSelection() {
        // WebKit keeps drawing its yellow find indicator over the last match until a search fails; an empty search
        // doesn't clear it. A search that can't match does. Then the selected match and Highlight All marks go too.
        webView.find("\u{2063}ikago-clear-find-\(UUID().uuidString)", configuration: WKFindConfiguration()) { _ in }
        webView.evaluateJavaScript("window.getSelection().removeAllRanges();" + FindHighlights.clearScript,
                                   in: nil, in: .defaultClient) { _ in }
    }

    // MARK: Media, scripting, printing

    /// Ends the page's camera and/or microphone capture (the site must ask again to resume).
    func stopCapture(camera: Bool = true, microphone: Bool = true) {
        if microphone, webView.microphoneCaptureState != .none { webView.setMicrophoneCaptureState(.none) }
        if camera, webView.cameraCaptureState != .none { webView.setCameraCaptureState(.none) }
    }

    /// Mutes or resumes a running capture without ending it.
    func setCaptureMuted(_ muted: Bool, microphone: Bool) {
        let state: WKMediaCaptureState = muted ? .muted : .active
        if microphone { if webView.microphoneCaptureState != .none { webView.setMicrophoneCaptureState(state) } }
        else if webView.cameraCaptureState != .none { webView.setCameraCaptureState(state) }
    }

    /// Mutes the page's sound the way WebKit's own page mute does, out of the page's sight: the page's media keep their
    /// volume and `muted`, so a player that follows its element (Apple Music sets its own volume to 0 when the element is
    /// muted) is unchanged when the tab is unmuted. Without that SPI, MediaMonitor's script mutes media in every frame
    /// that has reported media, and keeps new playback muted; re-applied after each load.
    func setMuted(_ muted: Bool) {
        isMuted = muted
        applyMute()
        reportMedia()
    }

    func applyMute() {
        if setPageAudioMuted(isMuted) { return }
        let script = "window.__ikagoSetMuted && window.__ikagoSetMuted(\(isMuted))"
        webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { _ in }
        for (_, entry) in audibleFrames where !entry.frame.isMainFrame {
            webView.evaluateJavaScript(script, in: entry.frame, in: .defaultClient) { _ in }
        }
    }

    // SPI: `WKWebView._mediaMutedState` and `_setPageMuted:` (`_WKMediaMutedState`, what Safari's tab mute uses); no
    // public page mute exists. The state also holds the capture mutes (camera, microphone, screen), so only the audio
    // bit changes: a muted camera never comes back on. Guarded; false without it.
    private static let audioMutedBit: UInt = 1 << 0  // _WKMediaAudioMuted

    private func setPageAudioMuted(_ muted: Bool) -> Bool {
        let get = NSSelectorFromString("_mediaMutedState"), set = NSSelectorFromString("_setPageMuted:")
        guard webView.responds(to: get), webView.responds(to: set),
              let getter = class_getMethodImplementation(type(of: webView), get),
              let setter = class_getMethodImplementation(type(of: webView), set) else { return false }
        typealias Get = @convention(c) (AnyObject, Selector) -> UInt
        typealias Set = @convention(c) (AnyObject, Selector, UInt) -> Void
        let current = unsafeBitCast(getter, to: Get.self)(webView, get)
        let next = muted ? current | Self.audioMutedBit : current & ~Self.audioMutedBit
        if next != current { unsafeBitCast(setter, to: Set.self)(webView, set, next) }
        return true
    }

    /// Runs `script` in an isolated world the page cannot see or tamper with.
    func evaluate(_ script: String) async throws -> Any? {
        try await webView.evaluateJavaScript(script, in: nil, contentWorld: .defaultClient)
    }

    /// Like `evaluate`, but `body` is a function body that may `await` and must `return`.
    func callAsync(_ body: String) async throws -> Any? {
        try await webView.callAsyncJavaScript(body, arguments: [:], in: nil, contentWorld: .defaultClient)
    }

    func printPage() {
        guard let window = webView.window, window.attachedSheet == nil else { return }
        let operation = webView.printOperation(with: NSPrintInfo.shared)
        operation.view?.frame = webView.bounds
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    // MARK: Developer tools (Web Inspector inside Ikago)

    /// Adds Inspect Element to the page's context menu.
    // SPI: WKPreferences "developerExtrasEnabled" — no public way to enable the in-app inspector.
    func setDeveloperTools(_ enabled: Bool) {
        webView.isInspectable = enabled  // Safari's Develop menu can attach only while this is on
        let preferences = webView.configuration.preferences
        guard preferences.responds(to: NSSelectorFromString("_setDeveloperExtrasEnabled:"))
            || preferences.responds(to: NSSelectorFromString("setDeveloperExtrasEnabled:")) else { return }
        preferences.setValue(enabled, forKey: "developerExtrasEnabled")
    }

    /// Opens or closes the Web Inspector docked in this page (⌥⌘I).
    // SPI: WKWebView._inspector (_WKInspector show/close/isVisible) — public API can't open it.
    func toggleInspector() {
        guard let inspector = inspectorObject else { return }
        let selector = NSSelectorFromString(isInspectorVisible ? "close" : "show")
        if inspector.responds(to: selector) { inspector.perform(selector) }
    }

    var isElementFullscreen: Bool { webView.fullscreenState != .notInFullscreen }

    func exitElementFullscreen() { webView.closeAllMediaPresentations {} }

    var isInspectorVisible: Bool {
        guard let inspector = inspectorObject, inspector.responds(to: NSSelectorFromString("isVisible")) else { return false }
        return (inspector.value(forKey: "isVisible") as? Bool) ?? false
    }

    private var inspectorObject: NSObject? {
        let selector = NSSelectorFromString("_inspector")
        guard webView.responds(to: selector) else { return nil }
        return webView.perform(selector)?.takeUnretainedValue() as? NSObject
    }

    func snapshot() async throws -> NSImage {
        try await webView.takeSnapshot(configuration: nil)
    }
}
