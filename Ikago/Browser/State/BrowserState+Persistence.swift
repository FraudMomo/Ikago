import Foundation

extension BrowserState {
    // MARK: Persistence

    /// Coalesces changes for a second, then saves off the main thread if anything differs from the last save.
    func scheduleSave() {
        if let primary { if !isFrozen { primary.scheduleSave() }; return }  // the first window saves every window
        guard !isFrozen, !isPrivate else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self, !self.isFrozen else { return }
            self.saveHistory(wait: false)
            let session = self.savedSnapshot()
            guard session != self.lastSavedSession else { return }
            self.lastSavedSession = session
            // Not saved: forget it, so the next change saves everything.
            self.store.saveInBackground(session) { [weak self] in self?.lastSavedSession = nil }
        }
    }

    /// Final save, then ignore every later mutation (quit / window close).
    func freezeForShutdown() {
        guard !isFrozen else { return }
        saveNow()
        isFrozen = true
    }

    /// Saves synchronously, after any background saves still queued, and always writes (so the backup catches up too).
    func saveNow() {
        if let primary { if !isFrozen { primary.scheduleSave() }; return }
        guard !isFrozen, !isPrivate else { return }
        saveTask?.cancel()
        saveHistory(wait: true)
        let session = savedSnapshot()
        lastSavedSession = store.saveAndWait(session) ? session : nil
    }

    /// What goes to disk: the session without history once history has its own store.
    private func savedSnapshot() -> Session {
        var session = snapshot()
        // Until then it stays in the session as older builds wrote it, within the session's own limit.
        session.history = historyReady ? [] : Array(session.history.prefix(Session.maxHistory))
        return session
    }

    /// Reads the history store, then merges in what this state already has: history from a session saved before the
    /// store, and visits made while it loaded. Only the first window's state has a store.
    func loadHistory() {
        guard primary == nil, !isPrivate, !isPreview, historyStore == nil else { return }
        let historyStore = HistoryStore(directory: store.directory)
        self.historyStore = historyStore
        historyStore.load { [weak self] stored in
            // A window after the first, or a preview, was made with `init(store:)` too: it never owns history.
            guard let self, self.historyStore === historyStore, self.primary == nil, !self.isPreview, !self.isFrozen else { return }
            let merged = HistoryStore.merge(stored, self.history)
            if merged != self.history { self.history = merged }
            self.historyReady = true
            self.savedHistoryGeneration = self.historyGeneration &- 1  // write once, so a session's history moves over
            self.shareChanges()
            self.scheduleSave()
        }
    }

    #if DEBUG
    /// Waits until history has been read from its store (checks that reopen a profile).
    func historyLoadedForChecks() async {
        for _ in 0..<500 where !historyReady { try? await Task.sleep(for: .milliseconds(10)) }
    }
    #endif

    /// Writes history to its store when it changed since the last write.
    private func saveHistory(wait: Bool) {
        guard historyReady, let historyStore, historyGeneration != savedHistoryGeneration else { return }
        savedHistoryGeneration = historyGeneration
        if wait { historyStore.saveAndWait(history) } else { historyStore.save(history) }
    }

    func snapshot() -> Session {
        var session = Session()
        session.tabs = tabs.filter { AddressResolver.isPageURL($0.url) || InternalPage(url: $0.url) != nil || ExtensionURL.isExtension($0.url) }.map(\.saved)
        session.active = session.tabs.contains { $0.id == activeTabID } ? activeTabID : session.tabs.first { $0.unloaded != true }?.id
        session.closed = closed
        session.history = history
        session.bookmarks = bookmarks
        session.bookmarkFolders = bookmarkFolders
        session.readingList = readingList.isEmpty ? nil : readingList
        var preferences = browserPreferences
        // Normalize sessions written while Show Names was stored as its own enum case.
        let railHover = preferences.railHoverEffect
        preferences.railHoverEffect = railHover
        session.browser = preferences
        session.theme = SpaceColors.presets.first { $0.colors == activeSpace.resolvedColors }?.name.lowercased() ?? "mist"
        session.layout = "vertical"  // read by older builds; the Top Bar layout is gone
        session.colorMode = colorMode.rawValue
        session.sidebarWidth = sidebarWidth
        session.ui = UISettings(glass: glassLevel != .off, inset: 1,  /* kept for older builds, which read it */ history: searchShowsHistory, devTools: developerTools,
                                gap: sidebarGap, address: addressStyle.rawValue)
        session.chrome = chromeLayout
        session.chromeOther = otherChromeLayout
        session.newTab = NewTabSettings(mode: newTabMode.rawValue, homepage: homepage, extensionID: newTabExtensionID, focusAddressBar: focusAddressBarOnNewTab)
        session.search = searchEngine.rawValue
        session.sidebar = sidebarVisible
        let savedIDs = Set(session.tabs.map(\.id))
        session.splits = splits.map { $0.filter(savedIDs.contains) }.filter { $0.count >= 2 }
        session.splitLayout = splitLayout.rawValue
        session.spaces = spaces
        session.activeSpace = activeSpaceID
        var remembered = Dictionary(uniqueKeysWithValues: lastActiveTab.map { ($0.key.uuidString, $0.value) })
        if let activeTabID { remembered[activeSpaceID.uuidString] = activeTabID }
        session.lastActiveTab = remembered.filter { savedIDs.contains($0.value) }
        session.folders = folders
        if primary == nil, !windowStates.isEmpty { session.windows = windowStates.filter { !$0.isFrozen && $0.webApp == nil }.map { $0.windowSnapshot() } }
        if primary == nil, !closedWindows.isEmpty { session.closedWindows = closedWindows }
        return session
    }

    func restore() {
        switch store.load() {
        case .fresh:
            if Self.isRealProfile(store) {
                applyNewProfileDefaults()
                pendingWelcome = true
            }
            return
        case .unreadable(let stamp):
            restoreWarning = "Your saved session could not be read. The original files were kept as session*.unreadable-\(stamp).json beside the session."
        case .loaded(let s):
            apply(s)
        }
        saveTask?.cancel()  // restoring is not a change
    }

    /// Takes on a saved session (from disk, or a copy for a private window).
    func apply(_ s: Session) {
        spaces = (s.spaces ?? []).isEmpty ? [.defaultSpace] : s.spaces!
        folders = s.folders ?? []
        let known = Set(spaces.map(\.id)), folderIDs = Set(folders.map(\.id))
        tabs = s.tabs.map { saved in
            let space = saved.space.flatMap(UUID.init(uuidString:)).flatMap { known.contains($0) ? $0 : nil }
            let tab = TabItem(id: saved.id, url: saved.url, title: saved.title, pinned: saved.pinned,
                           spaceID: space ?? spaces[0].id,
                           folderID: saved.folder.flatMap { folderIDs.contains($0) ? $0 : nil })
            tab.faviconURL = saved.favicon.flatMap(URL.init(string:))
            tab.isHibernating = saved.unloaded ?? false
            tab.pinAsRow = saved.pinAsRow ?? false
            tab.pinAfterFolderID = saved.pinAfterFolderID.flatMap { folderIDs.contains($0) ? $0 : nil }
            tab.pinAboveGrid = saved.pinned && saved.pinAboveGrid == true
            tab.history = saved.history
            tab.watch = isPrivate ? nil : WatchInterval(saved: saved.watch)
            tab.liveItem = tab.folderID == nil ? nil : saved.live
            tab.inChats = saved.pinned && saved.chat == true
            tab.lastUsed = saved.used.flatMap { $0.isFinite && $0 > 0 && $0 < 1e11 ? Date(timeIntervalSince1970: $0) : nil }
            return tab
        }
        tabs = tabs.filter(\.pinned) + tabs.filter { !$0.pinned }
        activeTabID = s.active ?? tabs.first { !$0.isHibernating }?.id
        activeSpaceID = tabs.first { $0.id == activeTabID }?.spaceID ?? s.activeSpace.flatMap { known.contains($0) ? $0 : nil } ?? spaces[0].id
        lastActiveTab = Dictionary(uniqueKeysWithValues: (s.lastActiveTab ?? [:]).compactMap { key, value in
            UUID(uuidString: key).map { ($0, value) }
        })
        closed = s.closed
        pendingWindows = s.windows ?? []
        // A closed window whose saved form no longer checks out is dropped, not the session.
        closedWindows = (s.closedWindows ?? []).filter { $0.isValid(besides: []) }
        history = s.history
        bookmarks = s.bookmarks ?? []
        bookmarkFolders = s.bookmarkFolders ?? []
        readingList = s.readingList ?? []
        browserPreferences = (s.browser ?? BrowserPreferences()).validated
        // The retired Top Bar (and older Chrome) layouts had their tabs on top: they continue as Top Tabs.
        if s.layout == "horizontal" || s.layout == "chrome", browserPreferences.sidebarTopTabs == nil {
            browserPreferences.sidebarTopTabs = true
        }
        colorMode = s.colorMode.flatMap(ColorMode.init(rawValue:)) ?? .system
        sidebarWidth = min(420, max(200, s.sidebarWidth ?? Self.defaultSidebarWidth))
        // Older sessions: the Liquid Glass switch and the window's glass preference become the level.
        if browserPreferences.glassLevel == nil, let glass = s.ui?.glass {
            let level = GlassLevel(legacyGlass: glass, surface: browserPreferences.glassWindow)
            if level != .everywhere { browserPreferences.glassLevel = level }  // unset already is Everywhere
        }
        browserPreferences.glassWindow = nil
        addressStyle = s.ui?.address.flatMap(AddressStyle.init(rawValue:)) ?? .integrated
        searchShowsHistory = s.ui?.history ?? true
        developerTools = s.ui?.devTools ?? true
        chromeLayout = s.chrome ?? ChromeLayout()
        otherChromeLayout = s.chromeOther
        if browserPreferences.pageIntelligence == true && s.browser?.assistantToolbarInitialized != true {
            preparePageAssistantToolbar()
        }
        convertSidebarShortcuts()
        newTabMode = s.newTab.flatMap { NewTabMode(rawValue: $0.mode) } ?? .commandBar
        homepage = s.newTab?.homepage ?? ""
        newTabExtensionID = s.newTab?.extensionID
        focusAddressBarOnNewTab = s.newTab?.focusAddressBar ?? false
        // Older sessions: a global theme becomes every Space's color.
        for i in spaces.indices {
            let colors = spaces[i].colors ?? SpaceColors.legacy(spaces[i].theme) ?? SpaceColors.legacy(s.theme) ?? .standard
            spaces[i].colors = SpaceColors.migrated(colors)
        }
        searchEngine = SearchEngine(rawValue: s.search) ?? .duckduckgo
        sidebarVisible = s.sidebar
        let tabIDs = Set(tabs.map(\.id))
        splits = (s.splits ?? s.split.map { [$0] } ?? []).map { $0.filter(tabIDs.contains) }.filter { $0.count >= 2 }
        splitLayout = s.splitLayout.flatMap(SplitLayout.init(rawValue:)) ?? ((s.splitVertical ?? true) ? .columns : .rows)
        saveTask?.cancel()
        if folders.contains(where: { $0.live != nil }) { startLiveFolderTimer() }
    }
}
