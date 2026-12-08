import AppKit
import Foundation

// MARK: - TabItem
/// Tab identity and metadata persist; live page contents do not. Restored pages start lazily.
@MainActor
@Observable
final class TabItem: Identifiable {
    let id: String
    var url: String {
        // A new site's page must not keep the last site's icon: views would fetch it for the new address and the
        // favicon cache would remember it for that site (wrong icons in suggestions and history).
        didSet { if faviconURL != nil, FaviconCache.siteKey(url) != FaviconCache.siteKey(oldValue) { faviconURL = nil } }
    }
    var title: String
    var pinned: Bool {
        // Only a pinned tab is in Chats.
        didSet { if !pinned { inChats = false } }
    }
    /// Shown in the Chats section (`BrowserState+Chats`) instead of in Essentials or the list: a pinned tab on an AI chat site.
    var inChats = false
    /// When the person last had this tab in front: the time a chat shows in the Chats section.
    var lastUsed: Date?
    /// Keep this pin in the sidebar list instead of its favorites grid.
    var pinAsRow = false
    /// Standalone row follows this group; nil places it above the groups.
    var pinAfterFolderID: String?
    /// With essentials shown: this pinned row sits above the grid instead of in the list below it.
    var pinAboveGrid = false
    var spaceID: UUID
    var folderID: String? {
        // Taken out of its live folder (or moved to another group), an item is an ordinary tab from then on.
        didSet { if folderID != oldValue { liveItem = nil } }
    }
    /// Set while this tab is an item of a live folder (`LiveSource`): its id in the source, whether it is unread, and
    /// whether the person opened it (so it stays when the source drops it).
    var liveItem: LiveItemMark?

    // Live state, except the unloaded marker and favicon URL saved below.
    var shouldStartInBackground = false
    /// The tab whose link opened this one, until the person selects some other tab (Chrome's opener): closing this tab
    /// then goes back to it. Not saved.
    @ObservationIgnored var openerID: String?
    /// Back history to restore when the page next starts, and kept current while it runs (`TabHistory`).
    @ObservationIgnored var history: TabHistory?
    var faviconURL: URL?
    /// The page's <meta name="theme-color"> (WebKit's `themeColor`), used to tint the top bar.
    var themeColor: NSColor?
    var hasLivePage = false
    var isUnloaded: Bool { isHibernating || (!hasLivePage && InternalPage(url: url) == nil) }
    /// A page that is gone says nothing new: its last title's count would be stale.
    var isHibernating = false { didSet { if isHibernating { clearAttention() } } }
    /// The engine showing this tab's page now (per-site engines can differ from the default).
    var engine: BrowserEngine?
    var isLoading = false
    var progress: Double = 0
    var canGoBack = false
    var canGoForward = false
    var isMuted = false
    var isPlayingAudio = false
    var playback = MediaPlaybackState()
    /// The page holds the camera / microphone (capturing or muted); `…Muted` while muted.
    var cameraActive = false
    var microphoneActive = false
    var cameraMuted = false
    var microphoneMuted = false
    /// What the page's title says is new (`TabAttention(title:)`), whether a notification came while another tab was
    /// shown, and whether a watched page's text changed since it was last seen. Runtime only. `attention` is what the
    /// tab's views draw.
    private(set) var titleAttention = TabAttention.none
    private(set) var hasNotification = false
    private(set) var hasChanged = false
    /// Reloaded in the background now and then, with a dot when its text changed (`TabWatcher`). Saved.
    var watch: WatchInterval? { didSet { if watch == nil { hasChanged = false; watchedDigest = nil } } }
    /// The fingerprint of the page's text when it was last seen (`PageWatch.digest`). Not saved: the first read after a
    /// launch is the new baseline.
    @ObservationIgnored private var watchedDigest: String?
    var attention: TabAttention {
        titleAttention != .none ? titleAttention : hasNotification || hasChanged || liveItem?.unread == true ? .dot : .none
    }

    /// An item of a live folder that was never opened is simply not loaded yet, not a sleeping page: it is drawn as it is.
    var showsSleeping: Bool { isUnloaded && (liveItem == nil || liveItem?.kept == true) }

    /// The tab was chosen: a live folder's item is read, and kept when its source drops it.
    func markOpened() {
        guard let mark = liveItem, mark.unread == true || mark.kept != true else { return }
        liveItem = LiveItemMark(id: mark.id, unread: nil, kept: true)
    }
    var loadError: String?
    /// WebKit's `hasOnlySecureContent`: false when an HTTPS page also loaded HTTP content.
    var hasOnlySecureContent = true

    init(id: String = UUID().uuidString, url: String, title: String = "", pinned: Bool = false,
         spaceID: UUID = SpaceProfile.defaultSpace.id, folderID: String? = nil) {
        self.id = id
        self.url = InternalPage(url: url)?.url ?? url
        self.title = title
        self.pinned = pinned
        self.spaceID = spaceID
        self.folderID = folderID
    }

    /// The page reported `title`. A count that drops to zero means it was read, which ends a notification's dot too.
    func readTitleAttention(_ title: String) {
        let next = TabAttention(title: title)
        guard next != titleAttention else { return }
        if next == .none { hasNotification = false }
        titleAttention = next
    }

    /// The page posted a notification: a dot if this tab isn't the one being looked at. Selecting the tab clears it.
    func noteNotification(whileActive active: Bool) {
        if !active && !hasNotification { hasNotification = true }
    }

    /// A watched page was read: a change since the last read is a dot, unless this tab is the one being looked at.
    /// The first read only sets what later ones are compared with.
    func noteWatchedText(_ digest: String, whileActive active: Bool) {
        if let last = watchedDigest, last != digest, !active { hasChanged = true }
        watchedDigest = digest
    }

    /// The tab was selected: what its dot said has been seen.
    func markSeen() {
        if hasNotification { hasNotification = false }
        if hasChanged { hasChanged = false }
    }

    /// Hibernating: a stale title or notification would lie. A watched page's change doesn't go stale, so it stays.
    func clearAttention() {
        titleAttention = .none
        if hasNotification { hasNotification = false }
    }

    var displayTitle: String {
        if let page = InternalPage(url: url) { return page.title }
        if !title.isEmpty { return title }
        if AddressResolver.isLocalFileURL(url), let file = URL(string: url) { return file.lastPathComponent }
        return AddressResolver.hostname(url).isEmpty ? "New Tab" : AddressResolver.hostname(url)
    }

    /// The title as VoiceOver reads it, with what is new ("Inbox, 3 unread").
    var spokenTitle: String { attention.spokenLabel.map { "\(displayTitle), \($0)" } ?? displayTitle }

    /// What the address field shows: the site, or the title for Ikago and extension pages.
    var addressLabel: String {
        if let page = InternalPage(url: url) { return page.title }
        if ExtensionURL.isExtension(url) { return displayTitle }
        let host = AddressResolver.hostname(url)
        return host.isEmpty ? displayTitle : host
    }

    /// The address as shown at rest: no scheme, no "www.", no lone trailing slash. Ikago's own pages and
    /// extension pages show their label.
    var shortAddress: String {
        guard AddressResolver.isWebURL(url), var components = URLComponents(string: url) else { return addressLabel }
        components.scheme = nil
        if let host = components.host, host.hasPrefix("www.") { components.host = String(host.dropFirst(4)) }
        var text = components.string ?? url
        if text.hasPrefix("//") { text.removeFirst(2) }
        if text.hasSuffix("/") && components.query == nil && components.fragment == nil { text.removeLast() }
        return text.removingPercentEncoding ?? text
    }

    var saved: SavedTab {
        SavedTab(id: id, url: url, title: title, pinned: pinned, space: spaceID.uuidString, folder: folderID, favicon: faviconURL?.absoluteString, unloaded: isHibernating, pinAsRow: pinAsRow, pinAfterFolderID: pinAfterFolderID, pinAboveGrid: pinAboveGrid ? true : nil, history: history?.isEmpty == false ? history : nil, watch: watch?.rawValue, live: liveItem, chat: inChats ? true : nil,
                 used: lastUsed.map { $0.timeIntervalSince1970.rounded() })
    }
}

/// On-disk tab record in `session.json`.
struct SavedTab: Codable, Equatable {
    var id: String
    var url: String
    var title: String
    var pinned: Bool
    // Later additions (absent in older sessions).
    var space: String? = nil
    var folder: String? = nil
    var favicon: String? = nil
    var unloaded: Bool? = nil
    var pinAsRow: Bool? = nil
    var pinAfterFolderID: String? = nil
    var pinAboveGrid: Bool? = nil
    /// Closed tabs only: the tab it followed in its Space, so ⌘⇧T puts it back in its place.
    var after: String? = nil
    var history: TabHistory? = nil
    /// `WatchInterval`'s seconds, for a watched tab.
    var watch: Int? = nil
    /// Closed tabs only: when it closed (seconds since 1970), so ⌘⇧T can tell it from a window closed since.
    var closedAt: Double? = nil
    /// An item of a live folder (`LiveItemMark`).
    var live: LiveItemMark? = nil
    /// A pinned tab shown in the Chats section.
    var chat: Bool? = nil
    /// When the tab was last in front (seconds since 1970).
    var used: Double? = nil
}

struct Visit: Codable, Equatable {
    var url: String
    var title: String
    var time: UInt64  // milliseconds since 1970, as written by older sessions
    /// Omnibox ranking, like Chromium's visit_count and typed_count. Optional so older profiles restore.
    var visits: Int? = nil
    var typed: Int? = nil
}

// MARK: - TabHistory
/// A tab's Back history, kept with the session (and with recently closed tabs) so it survives relaunch, unloading and
/// ⌘⇧T. WebKit's own `interactionState` restores everything (Back and Forward, scroll positions); every
/// engine also records the addresses behind the page, which is what a Chromium page (or a page that changed engine)
/// goes back through. Bounded: a few recent entries, and a WebKit state that fits in `maxState`.
struct TabHistory: Codable, Equatable {
    /// WebKit's `interactionState`, base64.
    var state: String? = nil
    /// The pages behind the current one, oldest first.
    var back: [String]? = nil
    /// The page this history leads up to. A page starting somewhere else (a tab that navigated to another address,
    /// or swapped its view for another engine or an extension's configuration) doesn't take it.
    var url: String? = nil

    static let maxBack = 12
    static let maxState = 32 * 1024

    /// Only web addresses, a few of the latest, each a sane length.
    static func trimmed(_ urls: [String]) -> [String]? {
        let kept = urls.filter { AddressResolver.isWebURL($0) && $0.utf8.count <= 2048 }.suffix(maxBack)
        return kept.isEmpty ? nil : Array(kept)
    }

    var isEmpty: Bool { state == nil && (back ?? []).isEmpty }

    /// Whether a page starting at `destination` should take this history.
    func leads(to destination: String) -> Bool { url == nil || url == destination }
}

// MARK: - TabPerformanceEntry
struct TabPerformanceEntry: Identifiable {
    let id: String
    let title: String
    let engine: String
    let status: String
    let pid: Int32?
    let parked: Int
}
