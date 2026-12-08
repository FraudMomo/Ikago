import Foundation
import WebKit

/// Maps a Space's profile ID to its WebKit storage. "Default" is the shared store; an
/// isolated Space (its UUID string) gets its own persistent `WKWebsiteDataStore`, so
/// cookies, logins and site data never cross Spaces. Every store is an identifier store, which keeps
/// all its files in one folder inside protected storage (`ProtectedStorage`); WebKit's built-in
/// `.default()` store is never used, because its cookie file can't be moved there.
@MainActor
enum WebProfiles {
    private static var stores: [String: WKWebsiteDataStore] = [:]
    /// Settings ▸ Developer tools; new pages read it, live pages are updated by the window.
    static var developerTools = true

    static func dataStore(for profileID: String) -> WKWebsiteDataStore {
        if let store = stores[profileID] { return store }
        let store: WKWebsiteDataStore
        if isTestMode, !isPrivate(profileID), let identifier = persistenceTestIdentifier {
            store = WKWebsiteDataStore(forIdentifier: identifier)
        } else if isTestMode || isPrivate(profileID) || CEFSessions.overrideRoot != nil {
            // CEFSessions.overrideRoot: a Chromium check run, whose WebKit pages must never reach real stores either.
            store = .nonPersistent()  // private windows: in memory only, gone when the window closes  // unattended tests never touch real cookies
        } else if profileID != "Default", let uuid = UUID(uuidString: profileID) {
            store = WKWebsiteDataStore(forIdentifier: uuid)
        } else {
            store = WKWebsiteDataStore(forIdentifier: ProtectedStorage.defaultStoreID)
        }
        stores[profileID] = store
        return store
    }

    /// Configuration for a new tab in `profileID`. Popups instead reuse the configuration
    /// WebKit hands to `createWebViewWith` (same store, opener kept).
    static func configuration(for profileID: String) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore(for: profileID)
        config.setURLSchemeHandler(ViewSourceSchemeHandler(store: config.websiteDataStore), forURLScheme: PageSource.scheme)
        if !isPrivate(profileID) { config.webExtensionController = ExtensionManager.shared.controller(for: profileID) }
        MediaMonitor.shared.install(in: config.userContentController)
        LinkHoverMonitor.shared.install(in: config.userContentController)
        WebStoreBridge.shared.install(in: config.userContentController)
        PasswordAutoFill.shared.install(in: config.userContentController)
        FormAutoFill.shared.install(in: config.userContentController)
        WebNotificationBridge.shared.install(in: config.userContentController)
        config.preferences.isElementFullscreenEnabled = true
        config.preferences.isFraudulentWebsiteWarningEnabled = BrowserSecurity.shared.preferences.fraudulentWebsiteWarning ?? true
        // WebKit's own popup blocker: window.open() needs a user gesture.
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        config.allowsAirPlayForMediaPlayback = true
        // Sites sniff for "Safari"; WKWebView's default user agent omits it.
        config.applicationNameForUserAgent = "Version/\(safariMajorVersion).0 Safari/605.1.15"
        return config
    }

    /// Safari's major version tracks macOS since macOS 26 (Safari 26).
    private static var safariMajorVersion: Int {
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        return major >= 26 ? major : 18
    }

    static func isPrivate(_ profileID: String) -> Bool { profileID.hasPrefix("Private-") }
    /// Whether a page's store belongs to a private window. Popups share their opener's store.
    static func isPrivateStore(_ store: WKWebsiteDataStore) -> Bool {
        stores.contains { isPrivate($0.key) && $0.value === store }
    }

    /// Writes every persistent store's cookies to disk before quitting. WebKit's networking
    /// process saves cookies lazily and exits with the app, so a write in flight at quit
    /// (a login, a rotated "remember this device" token) was lost, leaving an older file.
    /// Calls `completion` once, after every store answered or `timeout`; at once without the SPI.
    /// Callback-based (no Swift task) so it also finishes inside `.terminateLater`'s modal loop.
    static func flushCookies(timeout: TimeInterval = 2, evenOnChromium: Bool = false, completion: @escaping @MainActor () -> Void) {
        // On Chromium this would usually only start WebKit's network process to flush nothing, delaying
        // the quit. The exception is a switch to WebKit, which has just copied cookies into these stores.
        guard BrowserRuntime.runs(.webkit) || evenOnChromium else { return completion() }
        // SPI: -[WKHTTPCookieStore _flushCookiesToDiskWithCompletionHandler:]; no public flush exists.
        let selector = NSSelectorFromString("_flushCookiesToDiskWithCompletionHandler:")
        let persistent = stores.values.filter(\.isPersistent)
        let cookieStores = persistent.map(\.httpCookieStore).filter { $0.responds(to: selector) }
        guard !cookieStores.isEmpty else { return completion() }
        typealias Flush = @convention(c) (AnyObject, Selector, @escaping @convention(block) () -> Void) -> Void
        let pending = FlushCountdown(cookieStores.count, completion)
        for cookieStore in cookieStores {
            let flush = unsafeBitCast(cookieStore.method(for: selector), to: Flush.self)
            flush(cookieStore, selector) { MainActor.assumeIsolated { pending.tick() } }
        }
        let timer = Timer(timeInterval: timeout, repeats: false) { _ in MainActor.assumeIsolated { pending.finish() } }
        RunLoop.main.add(timer, forMode: .common)
    }

    static func clearWebKitWebsiteData(_ profileID: String) async {
        await dataStore(for: profileID).removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
    /// Clear Browsing Data in one Space's WebKit store: cookies and site storage and/or caches modified since `since`.
    static func removeWebKitData(_ profileID: String, storage: Bool, cache: Bool, since: Date?) async {
        let cacheTypes: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeFetchCache]
        let all = WKWebsiteDataStore.allWebsiteDataTypes()
        let types = (storage ? all.subtracting(cacheTypes) : []).union(cache ? cacheTypes.intersection(all) : [])
        guard !types.isEmpty else { return }
        await dataStore(for: profileID).removeData(ofTypes: types, modifiedSince: since ?? .distantPast)
    }
    /// One site's cookies and storage (records for its registrable domain) in a Space's WebKit store.
    static func removeWebKitData(_ profileID: String, forSite host: String) async {
        let store = dataStore(for: profileID), types = WKWebsiteDataStore.allWebsiteDataTypes()
        let site = PublicSuffix.registrableDomain(host.lowercased())
        let records = await store.dataRecords(ofTypes: types).filter { PublicSuffix.registrableDomain($0.displayName.lowercased()) == site }
        guard !records.isEmpty else { return }
        await store.removeData(ofTypes: types, for: records)
    }
    /// Erases a deleted isolated Space's WebKit storage: its data, then its folder. WebKit won't remove a store a
    /// closing page still holds; the folder, empty by then, goes at a later launch (`removeOrphanStores`).
    static func removeStore(_ profileID: String) async {
        await clearWebKitWebsiteData(profileID)
        guard !isTestMode, let identifier = storeIdentifier(profileID) else { return }
        stores[profileID] = nil
        try? await WKWebsiteDataStore.remove(forIdentifier: identifier)
    }

    /// Removes WebKit stores that no Space uses and that hold nothing: folders of Spaces deleted before Ikago removed
    /// them, or whose removal a closing page held up. A store with any data stays, whatever its Space, so a Space
    /// Ikago doesn't know of loses nothing.
    static func removeOrphanStores(keeping profileIDs: Set<String>) async {
        for identifier in orphans(await WKWebsiteDataStore.allDataStoreIdentifiers, keeping: profileIDs) {
            guard await holdsNothing(identifier) else { continue }
            try? await WKWebsiteDataStore.remove(forIdentifier: identifier)
        }
    }

    /// The stores among `identifiers` that are neither Default's, nor a Space's in `profileIDs`, nor open now.
    static func orphans(_ identifiers: [UUID], keeping profileIDs: Set<String>) -> [UUID] {
        let kept = Set(profileIDs.union(stores.keys).compactMap(storeIdentifier)).union([ProtectedStorage.defaultStoreID])
        return identifiers.filter { !kept.contains($0) }
    }

    /// Opens the store only to look, and lets it go before it is removed.
    private static func holdsNothing(_ identifier: UUID) async -> Bool {
        await WKWebsiteDataStore(forIdentifier: identifier).dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()).isEmpty
    }

    /// An isolated Space's own store; nil for Default and private windows.
    private static func storeIdentifier(_ profileID: String) -> UUID? {
        guard profileID != "Default", !isPrivate(profileID), let identifier = UUID(uuidString: profileID),
              identifier != ProtectedStorage.defaultStoreID else { return nil }
        return identifier
    }

    /// Drops a private window's store so its cookies and storage are released with it.
    static func forget(_ profileID: String) {
        stores[profileID] = nil
        if BrowserRuntime.runs(.chromium) { CEFSessions.forget(profileID) }
    }

    /// Explicit restart fixture only: a freshly generated, disposable UUID, never a user profile.
    static var persistenceTestIdentifier: UUID? {
        #if DEBUG
        guard isTestMode else { return nil }
        return DebugEnvironment.value("IKAGO_TEST_STORAGE_UUID").flatMap(UUID.init(uuidString:))
        #else
        return nil
        #endif
    }

    static var isTestMode: Bool {
        #if DEBUG
        DebugEnvironment.value("IKAGO_TEST_MODE") != nil
        #else
        false
        #endif
    }
}

/// Calls its completion once, when every flush has answered or on timeout.
@MainActor
private final class FlushCountdown {
    private var remaining: Int
    private var completion: (@MainActor () -> Void)?
    init(_ count: Int, _ completion: @escaping @MainActor () -> Void) { remaining = count; self.completion = completion }
    func tick() { remaining -= 1; if remaining <= 0 { finish() } }
    func finish() { completion?(); completion = nil }
}
