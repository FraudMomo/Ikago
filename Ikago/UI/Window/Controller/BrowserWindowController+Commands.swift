import AppKit
import PDFKit
import SwiftUI

/// Menu / keyboard actions. They travel the responder chain (window → this controller),
/// so the same selectors work whether focus is in SwiftUI, an overlay or a web view.
extension BrowserWindowController: BrowserCommands, NSMenuItemValidation {
    // MARK: BrowserCommands

    func goBack() { activeController?.goBack() }
    func goForward() { activeController?.goForward() }

    func reloadOrStop() {
        guard let tab = state.activeTab, let page = activeController?.page else { return }
        if tab.isLoading { page.stopLoading() } else { page.reload() }
    }

    var downloadsPresented: Bool { chrome.showDownloads }
    func toggleDownloads() {
        withAnimation(.ikagoQuick) { chrome.showDownloads.toggle() }
    }
    var devicesPresented: Bool { chrome.showDevices }
    func toggleDevices() {
        withAnimation(.ikagoQuick) { chrome.showDevices.toggle() }
    }
    func toggleSidebar() {
        guard state.webApp == nil else { return }
        chrome.showDownloads = false
        chrome.peeking = false
        withAnimation(.ikago) { state.sidebarVisible.toggle() }
    }

    func closeTab(_ id: String) {
        if findPanel(isFor: id) { closeFindBar() }
        state.closeTab(id)
        if state.tab(id)?.pinned == true { content.controller(for: id)?.hibernate() }
        // As in Chrome, a window closes with its last tab while another window is open (the first window then takes
        // over another one's tabs, `BrowserWindows.handOver`).
        if state.tabs.isEmpty, state.primary != nil || (BrowserWindows.primary === self && !BrowserWindows.others.isEmpty) {
            window?.performClose(nil)
        }
    }

    func unloadTab(_ id: String) {
        guard let released = state.unloadTab(id) else { return }
        content.controller(for: released)?.hibernate()
    }

    func newTab(inGroup id: String) {
        guard let folder = state.folders.first(where: { $0.id == id }), folder.live == nil, folder.role != .agents else { return }
        withAnimation(.ikago) {
            state.openFolderAncestors(from: id)
            _ = state.newTab(url: InternalPage.home.url, folderID: id)
        }
        showCommandPalette(newTab: false)
    }

    func unloadGroup(_ id: String) {
        for member in state.unloadFolder(id) { content.controller(for: member)?.hibernate() }
    }

    func hideGroup(_ id: String) {
        for member in state.hideFolder(id) { content.controller(for: member)?.hibernate() }
    }

    func showAgentStatus() {
        withAnimation(.island) { chrome.dismissedAgents = nil }
    }

    /// Delete Group: the group and the groups inside it go, and so do their tabs (closed, so ⌘⇧T brings them back one by
    /// one). Ungroup is the way to keep the tabs. More than one tab asks first.
    func deleteGroup(_ id: String) {
        guard let folder = state.folders.first(where: { $0.id == id }) else { return }
        let members = state.tabs(inSubtree: folder)
        let delete = { [weak self] in
            guard let self else { return }
            withAnimation(.ikago) {
                // The group goes first: a tab in a group above the New Tab line only unloads when closed.
                self.state.deleteFolderTree(id)
                for tab in members { self.closeTab(tab.id) }
            }
        }
        guard members.count > 1, let window else { return delete() }
        let alert = NSAlert()
        alert.messageText = "Delete “\(folder.name)”?"
        alert.informativeText = "Its \(members.count) tabs close too. To keep them, choose Ungroup instead."
        alert.addButton(withTitle: "Delete Group")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { delete() } }
    }

    /// Tab ▸ Show Hidden Group.
    @objc func reopenGroup(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        state.reopenFolder(id)
    }

    func setCaptureMuted(_ id: String, microphone: Bool, muted: Bool) {
        content.controller(for: id)?.page?.setCaptureMuted(muted, microphone: microphone)
    }

    func stopCapture(_ id: String, microphone: Bool) {
        content.controller(for: id)?.page?.stopCapture(camera: !microphone, microphone: microphone)
    }

    func toggleMute(_ id: String) {
        guard let tab = state.tab(id) else { return }
        tab.isMuted.toggle()
        content.controller(for: id)?.page?.setMuted(tab.isMuted)
    }

    func splitWith(_ id: String) { state.splitActive(with: id) }

    func openInNewTab(_ url: String) {
        openTabForExtension(url: url, active: true, pinned: false, useNewTabPosition: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Bookmarks ▸ a bookmark (`BookmarksMenu`). ⌘-click opens it in a new tab.
    @objc func openBookmarkFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let bookmark = state.bookmarks.first(where: { $0.id == id }) else { return }
        openBookmark(bookmark, forceNewTab: NSEvent.modifierFlags.contains(.command))
    }

    func openBookmark(_ bookmark: Bookmark, forceNewTab: Bool = false) {
        dismissCommandPalette()
        chrome.showDownloads = false
        withAnimation(.ikago) { _ = state.openBookmark(bookmark, forceNewTab: forceNewTab) }
        window?.makeKeyAndOrderFront(nil)
    }

    var activeExtensionTab: TabController? { activeController }

    // MARK: Extensions

    func installFromWebStore(_ id: String) {
        Task { await installFromWebStore(id: id) }
    }

    /// Downloads, asks the user, installs. Returns whether the extension ended up installed.
    @discardableResult
    func installFromWebStore(id: String) async -> Bool {
        do {
            let folder = try await WebStoreInstaller.download(id: id)
            defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
            return try await ExtensionManager.shared.install(unpackedAt: folder, id: id, fromWebStore: true)
        } catch {
            ExtensionManager.shared.installIssue = error.localizedDescription
            presentError(error, title: "Couldn't add the extension")
            return false
        }
    }

    func installLocalExtension(at url: URL) {
        Task {
            do {
                var folder = url
                if !url.hasDirectoryPath {
                    folder = try WebStoreInstaller.unpack(packageData: try Data(contentsOf: url))
                } else {
                    let copy = FileManager.default.temporaryDirectory.appending(path: "ikago-ext-\(UUID().uuidString)")
                    try FileManager.default.copyItem(at: url, to: copy)
                    folder = copy
                }
                try await ExtensionManager.shared.install(unpackedAt: folder, id: WebStoreInstaller.localID(for: url),
                                                          fromWebStore: false)
            } catch {
                ExtensionManager.shared.installIssue = error.localizedDescription
            presentError(error, title: "Couldn't add the extension")
            }
        }
    }

    func installSafariExtension(at appex: URL) {
        Task {
            do { try await ExtensionManager.shared.installSafariExtension(at: appex) } catch {
                ExtensionManager.shared.installIssue = error.localizedDescription
            presentError(error, title: "Couldn't add the extension")
            }
        }
    }

    private func presentError(_ error: Error, title: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        if let window, window.attachedSheet == nil { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }

    private func findPanel(isFor id: String) -> Bool { id == state.activeTabID }

    // MARK: Menu actions

    @objc func newTab(_ sender: Any?) { newTab() }
    @objc func openLocation(_ sender: Any?) { showCommandPalette(newTab: false) }
    @objc func openCommandBar(_ sender: Any?) { showCommandBar() }
    @objc func closeCurrentTab(_ sender: Any?) {
        if state.webApp != nil { return window?.performClose(sender) ?? () }
        if let id = state.activeTabID { closeTab(id) } else { window?.performClose(sender) }
    }
    /// Chrome's ⌘⇧T: whatever closed last, one of this window's tabs or a whole window.
    @objc func reopenClosedTab(_ sender: Any?) {
        if state.reopensWindowNext, BrowserWindows.reopenClosedWindow() { return }
        state.reopenClosedTab()
    }
    @objc func stopLoadingPage(_ sender: Any?) { activeController?.page?.stopLoading() }
    @objc func reloadPage(_ sender: Any?) { activeController?.page?.reload() }
    @objc func hardReloadPage(_ sender: Any?) { activeController?.page?.reloadIgnoringCache() }
    @objc func navigateBack(_ sender: Any?) { goBack() }
    @objc func navigateForward(_ sender: Any?) { goForward() }
    @objc func toggleIkagoSidebar(_ sender: Any?) { toggleSidebar() }
    func showFullSidebar() {
        chrome.rail.reset()
        withAnimation(.ikago) {
            state.browserPreferences.sidebarCompact = nil
            state.sidebarVisible = true
        }
    }

    func cycleSidebar() {
        chrome.showDownloads = false
        chrome.peeking = false
        withAnimation(.ikago) {
            // Top Tabs has no full sidebar: the button shows and hides the rail.
            if state.usesTabsLayout {
                state.sidebarVisible.toggle()
            } else if !state.sidebarVisible {
                state.browserPreferences.sidebarCompact = nil
                state.sidebarVisible = true
            } else if state.showsSidebarRail {
                state.sidebarVisible = false
            } else {
                state.browserPreferences.sidebarCompact = true
            }
        }
    }

    /// Sidebar layout: the full sidebar or its rail of icons. A hidden sidebar comes back in the chosen form.
    @objc func toggleCompactSidebar(_ sender: Any?) {
        chrome.peeking = false
        let compact = state.showsSidebarRail
        if state.usesTabsLayout { return toggleSidebar() }
        withAnimation(.ikago) {
            state.browserPreferences.sidebarCompact = compact ? nil : true
            state.sidebarVisible = true
        }
    }
    @objc func findInPage(_ sender: Any?) { showFindBar() }
    /// ⌘G with the bar closed opens this tab's own find (another tab's search never carries over).
    @objc func findNextMatch(_ sender: Any?) { chrome.showFind ? find.search(forward: true, next: true) : showFindBar() }
    @objc func findPreviousMatch(_ sender: Any?) { chrome.showFind ? find.search(forward: false, next: true) : showFindBar() }
    /// The Print card over the window (`PrintPageSheet`): one at a time, and not with another card.
    @objc func printCurrentPage(_ sender: Any?) {
        guard activeController?.page != nil, !chrome.showPrintPage else { return }
        chrome.showSiteInfo = false
        chrome.showSavePage = false
        chrome.showPrintPage = true
    }
    @objc func toggleReader(_ sender: Any?) { activeController?.toggleReader() }
    /// Save Page's choices over the window (`SavePageSheet`).
    @objc func savePageAs(_ sender: Any?) {
        guard activeController?.page != nil, state.activeTab.map({ AddressResolver.isWebURL($0.url) }) == true else { return }
        chrome.showSiteInfo = false
        chrome.showPrintPage = false
        chrome.showSavePage = true
    }

    func savePage(_ format: PageSaveFormat, copy: Bool) async throws -> Bool {
        guard let page = activeController?.page, let tab = state.activeTab else { throw PageSaveError.failed }
        if copy { try await PageSaver.copy(page, format: format); return true }
        return try await PageSaver.save(page, format: format, title: tab.title, in: window)
    }
    func printJob() -> PrintJob? {
        guard let page = activeController?.page, let tab = state.activeTab else { return nil }
        return PrintJob(page: page, title: tab.displayTitle, address: tab.url)
    }

    func printDocument(_ document: PDFDocument, options: PrintOptions, panel: Bool) -> Bool {
        PagePrinter.print(document, options: options, title: state.activeTab?.displayTitle ?? "", panel: panel, in: window)
    }

    func savePrintedPDF(_ data: Data) async throws -> Bool {
        guard let tab = state.activeTab else { throw PageSaveError.failed }
        return try await PagePrinter.savePDF(data, title: tab.title, address: tab.url, in: window)
    }
    @objc func nextTab(_ sender: Any?) { state.selectAdjacent(1) }
    @objc func previousTab(_ sender: Any?) { state.selectAdjacent(-1) }
    /// Cmd+1…8 select by position, Cmd+9 selects the last tab (Chrome convention).
    @objc func selectTabByNumber(_ sender: NSMenuItem) { state.selectNumberedTab(sender.tag) }
    @objc func splitView(_ sender: Any?) { state.splitActive() }
    @objc func unsplitView(_ sender: Any?) { state.unsplit() }
    @objc func toggleSplitOrientation(_ sender: Any?) { state.toggleSplitOrientation() }
    @objc func togglePinTab(_ sender: Any?) { if let id = state.activeTabID { state.togglePin(id) } }
    /// Adds the shown tab to the Chats section, or takes it out.
    @objc func toggleChatTab(_ sender: Any?) {
        guard let tab = state.activeTab else { return }
        withAnimation(.ikago) { if tab.inChats { state.removeFromChats(tab.id) } else { state.addToChats(tab.id) } }
    }
    /// Shows or hides the Chats section (where the Space has chats).
    @objc func toggleChatsSection(_ sender: Any?) { withAnimation(.ikago) { state.setChatsHidden(!state.chatsHidden) } }
    @objc func toggleMuteTab(_ sender: Any?) { if let id = state.activeTabID { toggleMute(id) } }
    @objc func copyPageAddress(_ sender: Any?) {
        guard let url = state.activeTab?.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
    }
    @objc func zoomInPage(_ sender: Any?) { adjustZoom(+1) }
    @objc func zoomOutPage(_ sender: Any?) { adjustZoom(-1) }
    @objc func resetPageZoom(_ sender: Any?) { activeController?.page?.zoomLevel = 0 }
    @objc func showDownloads(_ sender: Any?) { toggleDownloads() }
    @objc func toggleDevTools(_ sender: Any?) {
        guard state.developerTools else { return }
        activeController?.page?.toggleInspector()
    }
    /// View Source: a new tab beside this one with the page's source, as this tab received it (`PageSource`).
    @objc func viewPageSource(_ sender: Any?) {
        guard let tab = state.activeTab, let page = activeController?.page, let address = PageSource.address(for: tab.url) else { return }
        let url = tab.url
        Task { @MainActor [weak self] in
            if let source = await page.pageSource() { PageSource.capture(source, for: url) }
            self?.openInNewTab(address)
        }
    }
    @objc func bookmarkPage(_ sender: Any?) { if let tab = state.activeTab { state.addBookmark(tab) } }
    @objc func showBookmarks(_ sender: Any?) { openPage(.bookmarks) }
    @objc func showReadingList(_ sender: Any?) { openPage(.readingList) }
    @objc func addToReadingList(_ sender: Any?) { if let tab = state.activeTab { state.addToReadingList(tab) } }
    @objc func showHistory(_ sender: Any?) { openPage(.history) }
    @objc func showNotes(_ sender: Any?) { openPage(.notes) }
    @objc func showIkagoSettings(_ sender: Any?) { showSettings() }
    @objc func selectColorMode(_ sender: NSMenuItem) {
        if let mode = ColorMode.allCases[safe: sender.tag] { withAnimation(.ikago) { state.colorMode = mode } }
    }

    /// One 10 % step (`PageZoom`).
    private func adjustZoom(_ direction: Int) {
        guard let page = activeController?.page else { return }
        page.zoomPercent = PageZoom.stepped(page.zoomPercent, by: direction)
    }

    // MARK: Validation

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let tab = state.activeTab
        switch item.action {
        case #selector(toggleReader(_:)):
            item.title = activeController?.isReading == true ? "Hide Reader" : "Show Reader"
            return activeController?.isStarted == true && AddressResolver.isWebURL(activeController?.page?.currentURL ?? "")
        case #selector(installWebApp(_:)):
            return state.webApp == nil && !state.isPrivate && AddressResolver.isWebURL(activeController?.page?.currentURL ?? "")
        case #selector(translatePage(_:)):
            item.title = activeController?.translation != nil ? "Show Original" : "Translate Page"
            return activeController?.isStarted == true && AddressResolver.isWebURL(activeController?.page?.currentURL ?? "")
        case #selector(stickNoteOnSite(_:)): return tab.map { Note.origin(of: $0.url) != nil } == true
        case #selector(askThisPage(_:)): return state.browserPreferences.pageIntelligence == true
        case #selector(showWhatsNew(_:)): return WhatsNew.shared.notes != nil
        case #selector(togglePerformanceStats(_:)):
            item.state = showsPerformanceStats ? .on : .off
            return true
        case #selector(toggleBookmarksBar(_:)):
            item.title = state.showsBookmarksBar ? "Hide Bookmarks Bar" : "Show Bookmarks Bar"
            return true
        case #selector(bookmarkPage(_:)):
            let saved = state.bookmarks.contains { $0.url == tab?.url }
            item.title = saved ? "Page Bookmarked" : "Bookmark This Page"
            return !saved && tab.map { AddressResolver.isWebURL($0.url) } == true
        case #selector(navigateBack(_:)): return tab?.canGoBack == true
        case #selector(stopLoadingPage(_:)): return tab?.isLoading == true
        case #selector(navigateForward(_:)): return tab?.canGoForward == true
        case #selector(reopenClosedTab(_:)): return !state.closed.isEmpty || (!state.isPrivate && !(state.primary ?? state).closedWindows.isEmpty)
        case #selector(moveTabToNewWindow(_:)): return state.activeTabID.map { BrowserWindows.canMoveOut($0, from: self) } == true
        case #selector(unsplitView(_:)), #selector(toggleSplitOrientation(_:)): return state.visibleTabIDs.count > 1
        case #selector(splitView(_:)): return tab != nil && state.visibleTabIDs.count < 4
        case #selector(toggleCompactSidebar(_:)):
            item.title = state.showsSidebarRail ? "Expand Sidebar" : "Compact Sidebar"
            return !state.usesTabsLayout
        case #selector(toggleIkagoSidebar(_:)):
            item.title = state.sidebarVisible ? "Hide Sidebar" : "Show Sidebar"
            return true
        case #selector(togglePinTab(_:)):
            item.title = tab?.pinned == true ? "Unpin Tab" : "Pin Tab"
            return tab != nil
        case #selector(toggleChatTab(_:)):
            item.title = tab?.inChats == true ? "Remove from Chats" : "Add to Chats"
            return tab.map { $0.inChats || state.canAddToChats($0) } == true
        case #selector(toggleChatsSection(_:)):
            item.title = state.chatsHidden ? "Show Chats Section" : "Hide Chats Section"
            return !state.chatTabs.isEmpty
        case #selector(toggleMuteTab(_:)):
            item.title = tab?.isMuted == true ? "Unmute Tab" : "Mute Tab"
            return tab != nil
        case #selector(toggleDevTools(_:)):
            item.state = activeController?.page?.isInspectorVisible == true ? .on : .off
            return state.developerTools && activeController?.page != nil
        case #selector(addToReadingList(_:)):
            item.title = tab.map { state.isInReadingList($0.url) } == true ? "Added to Reading List" : "Add to Reading List"
            return !state.isPrivate && tab.map { AddressResolver.isWebURL($0.url) && !state.isInReadingList($0.url) } == true
        case #selector(viewPageSource(_:)):
            return activeController?.page != nil && tab.flatMap { PageSource.address(for: $0.url) } != nil
        case #selector(selectColorMode(_:)):
            item.state = ColorMode.allCases[safe: item.tag] == state.colorMode ? .on : .off
            return true
        case #selector(reloadPage(_:)), #selector(hardReloadPage(_:)), #selector(findInPage(_:)),
             #selector(findNextMatch(_:)), #selector(findPreviousMatch(_:)), #selector(printCurrentPage(_:)), #selector(savePageAs(_:)),
             #selector(copyPageAddress(_:)), #selector(zoomInPage(_:)), #selector(zoomOutPage(_:)),
             #selector(resetPageZoom(_:)):
            return activeController?.isStarted == true
        default: return true
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
