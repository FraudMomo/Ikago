import Foundation

extension BrowserState {
    /// Watches a tab's page for changes every `interval`, or stops (nil). Web pages only, and never in a private window.
    func watch(_ id: String, every interval: WatchInterval?) {
        guard let tab = tab(id), !isPrivate, interval == nil || AddressResolver.isWebURL(tab.url) else { return }
        tab.watch = interval
        scheduleSave()
    }
}
