import Foundation

// MARK: - Favicon
extension TabController {
    func webTab(_ page: WebTab, didFindFavicon url: URL?, otherMode: URL?) {
        guard let url else { return }
        let pageURL = tab.url, persist = !isPrivate, dark = FaviconCache.shared.dark
        Task { [weak self, weak page] in
            guard await FaviconCache.shared.image(for: url, persist: persist, dark: dark) != nil,
                  let self, let page, self.page === page, self.tab.url == pageURL else { return }
            _ = await FaviconCache.shared.image(pageURL: pageURL, iconURL: url, persist: persist, dark: dark)
            // Only populate the other mode's slot when the site explicitly declared a separate icon for it or an SVG
            // with `prefers-color-scheme`; otherwise we'd poison `!dark` with a single-mode icon.
            if let otherMode {
                let raw = FaviconCache.shared.originals.object(forKey: otherMode.absoluteString as NSString).map { $0 as Data }
                let distinctOrAdaptive = otherMode != url || raw.map(FaviconCache.isColorSchemeSVG) == true
                if distinctOrAdaptive {
                    _ = await FaviconCache.shared.image(pageURL: pageURL, iconURL: otherMode, persist: persist, dark: !dark)
                }
            }
            // Unchanged icon: nothing new for the tab, its bookmarks or the session.
            guard self.tab.faviconURL != url else { return }
            self.tab.faviconURL = url
            if let state = self.browserState {
                for index in state.bookmarks.indices where BrowserState.pageKey(state.bookmarks[index].url) == BrowserState.pageKey(pageURL) {
                    state.bookmarks[index].favicon = url.absoluteString
                }
                state.scheduleSave()
            }
        }
    }
}

// MARK: - Media
extension TabController {
    func webTab(_ page: WebTab, didChangePlayback playback: MediaPlaybackState) {
        guard page === self.page, tab.playback != playback else { return }
        tab.playback = playback
    }
}

// MARK: - History
/// Back history across relaunch, unloading and ⌘⇧T (`TabHistory`): recorded whenever a page finishes loading, given
/// back when the page next starts. WebKit restores its own; Chromium can't, so Back walks the saved addresses
/// (`EngineHandoff.restoredBack`), each replacing the current entry so the page's own Back never points forward.
extension TabController {
    func captureHistory() {
        guard let page else { return }
        Task { [weak self] in await self?.recordHistory(of: page) }
    }

    /// Keeps the page's history in the tab, for its next start: after sleep, relaunch or ⌘⇧T.
    func recordHistory(of page: WebTab) async {
        guard self.page === page, !isPrivate, AddressResolver.isPageURL(tab.url) else { return }
        let restored = handoff.restoredBack, current = tab.url
        guard let history = await page.sessionHistory() ?? (restored.isEmpty ? nil : TabHistory()),
              self.page === page else { return }
        var merged = history
        merged.back = TabHistory.trimmed(restored + (history.back ?? []))
        merged.url = current
        guard tab.history != merged else { return }
        tab.history = merged.isEmpty ? nil : merged
        browserState?.scheduleSave()
    }

    /// A page that hasn't loaded yet takes the tab's saved history, once, if it was recorded for the page it starts at.
    /// True when the page restored it (and its page) itself.
    func restoreHistory(into page: WebTab, destination: String) -> Bool {
        guard let history = tab.history, !isPrivate else { return false }
        tab.history = nil  // recorded again when this page finishes loading
        guard history.leads(to: destination) else { return false }
        if page.restoreHistory(history) { return true }
        handoff.restoredBack = history.back ?? []
        refreshHistoryButtons()
        return false
    }

    /// Back past the page's own history, into the saved addresses. False when there are none left.
    func goBackThroughRestored() -> Bool {
        guard !handoff.pageCanGoBack, handoff.previous == nil, handoff.previousDestination == nil,
              let url = handoff.restoredBack.popLast(), let page else { return false }
        page.replace(with: url)
        refreshHistoryButtons()
        return true
    }
}

// MARK: - Memory
extension TabController {
    /// Whether the tab can sleep and wake as it was: what the person wrote stays (`WebTab.canReleaseMemory`), and so does
    /// its Back and Forward, which `recordHistory` keeps for the wake. Private tabs keep no history, so theirs keeps
    /// them awake, as does history that crosses engines (`EngineHandoff`).
    func canReleaseMemory() async -> Bool {
        guard handoff.previous == nil, handoff.next == nil,
              handoff.previousDestination == nil, handoff.nextDestination == nil else { return false }
        guard let page, !page.isInspectorVisible else { return false }
        if isPrivate, await page.hasNavigationHistory() { return false }
        return await page.canReleaseMemory()
    }

    /// Release recreatable hidden history documents first, keeping their navigation destinations.
    func releaseParkedMemory() async {
        if let previous = handoff.previous,
           await canReleaseParked(previous), handoff.previous === previous, previous !== page {
            handoff.previousDestination = (previous.currentURL, previous.engine)
            handoff.previous = nil
            previous.tearDown()
        }
        if let next = handoff.next,
           await canReleaseParked(next), handoff.next === next, next !== page {
            handoff.nextDestination = (next.currentURL, next.engine)
            handoff.next = nil
            next.tearDown()
        }
        refreshHistoryButtons()
    }

    private func canReleaseParked(_ page: WebTab) async -> Bool {
        func idle() -> Bool {
            !page.isLoading && !page.isInspectorVisible && !page.isAudible
        }
        guard idle() else { return false }
        let url = page.currentURL
        // Only its address comes back, so a parked page with history of its own stays.
        guard !(await page.hasNavigationHistory()) else { return false }
        let safe = await page.canReleaseMemory()
        return safe && idle() && page.currentURL == url
    }
}
