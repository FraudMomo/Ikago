import Foundation

// MARK: - Watching
/// A watched tab (`TabItem.watch`) is reloaded now and then, and its page's text is compared with the last read. Both
/// engines read through `WebTab.callAsync`, in the isolated world.
extension TabController {
    /// How long a loaded page gets to draw itself before its text is read, for pages that build themselves in script.
    static let watchSettle = Duration.seconds(1)

    /// The watch's time came: reload the page quietly. A page that has no view (just restored, or put to sleep) is
    /// started instead, and stays awake: a watched tab never sleeps by itself. Skipped while the person is on the tab or
    /// the page is busy (loading, playing sound, holding the camera or microphone).
    func checkWatchedPage() {
        guard let state, !state.isFrozen, !isClosing, !isActive, tab.watch != nil, AddressResolver.isWebURL(tab.url),
              !tab.isLoading, !tab.isPlayingAudio, !tab.playback.playing, !tab.cameraActive, !tab.microphoneActive else { return }
        if let page {
            page.setMuted(true)
            page.reloadIgnoringCache()
        } else {
            startIfNeeded()
            page?.setMuted(true)
        }
    }

    /// Reads the page's text once it has settled, and tells the tab. A page that failed to load, or is loading again,
    /// is left alone: the last good read stays what changes are compared with.
    func readWatchedPage() {
        watchRead?.cancel()
        watchRead = Task { [weak self] in
            try? await Task.sleep(for: Self.watchSettle)
            guard let self, !Task.isCancelled, let page, tab.watch != nil, !tab.isLoading, tab.loadError == nil else { return }
            let text = try? await page.callAsync(PageWatch.textScript) as? String
            // The check's silence ends with the read (a person who selected the tab meanwhile hears it again).
            if self.page === page { page.setMuted(tab.isMuted) }
            guard let text, !Task.isCancelled, self.page === page, tab.loadError == nil else { return }
            tab.noteWatchedText(PageWatch.digest(text), whileActive: isActive)
        }
    }
}
