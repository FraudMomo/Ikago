import Foundation

extension BrowserState {
    /// The launch's choice of what to show (Settings ▸ On Startup), taken once as the first window opens over a restored
    /// session. A new tab or the chosen pages open in front of the saved tabs; a chosen page already open in the Space is
    /// shown again rather than opened twice, so tabs don't pile up launch after launch. A fresh start closes every tab
    /// that isn't pinned (or in a pinned group), each as a close does, so Recently Closed can bring them back.
    func applyStartup() {
        switch browserPreferences.onStartup ?? .continueSession {
        case .continueSession:
            return
        case .newTab:
            newTab(url: startPageURL)
        case .freshStart:
            for tab in tabs where !tab.pinned && !isInPinnedFolder(tab) { closeTab(tab.id) }
            newTab(url: startPageURL)
        case .pages:
            let urls = (browserPreferences.startupPages ?? []).prefix(StartupBehavior.pageLimit)
                .compactMap { try? AddressResolver.resolve($0, engine: searchEngine) }
            var first: String?
            for url in urls {
                let open = tabs.first { $0.spaceID == activeSpaceID && $0.url == url }
                let id = open?.id ?? newTab(url: url, select: false)?.id
                if first == nil { first = id }
            }
            if let first { select(first) }
        }
    }
}
