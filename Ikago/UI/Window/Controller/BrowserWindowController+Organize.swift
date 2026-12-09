import AppKit
import SwiftUI
import WebKit

// MARK: - Organize
/// Spaces, folders and the Library panel: the commands behind the sidebar's organising UI.
extension BrowserWindowController {
    // MARK: Spaces

    func newSpace() {
        chrome.showNewSpace = true
    }

    func customizeFolder(_ id: String) { chrome.editFolderID = id }

    func newLiveFolder() { if !state.isPrivate { chrome.liveFolderSheet = LiveFolderSheetRequest(folderID: nil) } }

    func editLiveSource(_ id: String) {
        if state.folders.contains(where: { $0.id == id && $0.live != nil }) { chrome.liveFolderSheet = LiveFolderSheetRequest(folderID: id) }
    }

    @objc func newLiveFolderAction(_ sender: Any?) { newLiveFolder() }

    func manageSpaces() { chrome.showManageSpaces = true }

    func editSpace(_ id: UUID) {
        guard state.spaces.contains(where: { $0.id == id }) else { return }
        chrome.editSpaceID = id
    }

    /// Confirms, then deletes the Space's tabs, and for an isolated Space its website data.
    func deleteSpace(_ id: UUID) {
        guard let space = state.spaces.first(where: { $0.id == id }), state.spaces.count > 1 else { return }
        Task {
            let alert = NSAlert()
            alert.messageText = "Delete “\(space.name)”?"
            alert.informativeText = space.isolated
                ? "Its tabs close, and its logins, cookies and site data are erased."
                : "Its tabs and groups close."
            alert.addButton(withTitle: "Delete Space")
            alert.addButton(withTitle: "Cancel")
            alert.buttons.first?.hasDestructiveAction = true
            guard let window, await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { return }
            state.deleteSpace(id)
            if space.isolated {
                // Erase it from both engines: its data may be in either after a switch.
                CEFSessions.scheduleProfileRemoval(space.profileID)
                await WebProfiles.removeStore(space.profileID)
            }
        }
    }

    @objc func newSpaceAction(_ sender: Any?) { newSpace() }
    @objc func manageSpacesAction(_ sender: Any?) { manageSpaces() }
    @objc func newPrivateWindow(_ sender: Any?) { (NSApp.delegate as? AppDelegate)?.openPrivateWindow() }
    @objc func nextSpace(_ sender: Any?) { state.selectAdjacentSpace(1) }
    @objc func previousSpace(_ sender: Any?) { state.selectAdjacentSpace(-1) }

    // MARK: Folders

    /// New folder in the active Space, holding `tabID` if given.
    func newFolder(with tabID: String?) {
        Task {
            if let name = await TextPrompt.ask("New Group", value: "", in: window) {
                state.createFolder(named: name, with: tabID)
            }
        }
    }

    func renameFolder(_ id: String) {
        guard let folder = state.folders.first(where: { $0.id == id }) else { return }
        Task {
            if let name = await TextPrompt.ask("Rename Group", value: folder.name, in: window) {
                state.renameFolder(id, to: name)
            }
        }
    }

    /// The emoji viewer opens beside the field, so one click picks one; only the first emoji counts.
    func chooseFolderEmoji(_ id: String) {
        guard let folder = state.folders.first(where: { $0.id == id }) else { return }
        Task {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.orderFrontCharacterPalette(nil) }
            guard let text = await TextPrompt.ask("Group Emoji", value: folder.emojiIcon ?? "", in: window),
                  let first = text.first, first.unicodeScalars.contains(where: { $0.properties.isEmoji && ($0.properties.isEmojiPresentation || $0.value > 0x238C) })
            else { return }
            withAnimation(.ikago) { state.setFolderIcon(id, to: String(first)) }
        }
    }
}

/// One-line text input as a sheet. Returns nil when cancelled or empty. `text` fills the field to begin with; with
/// `allowsEmpty` an empty field answers "" (so the caller can clear a setting) instead of nil.
@MainActor
enum TextPrompt {
    static func ask(_ title: String, value: String, text: String = "", limit: Int = 60, allowsEmpty: Bool = false,
                    in window: NSWindow?) async -> String? {
        guard let browser = window?.windowController as? BrowserWindowController else { return nil }
        return await withCheckedContinuation { continuation in
            browser.chrome.textPrompt?.finish(nil)
            browser.chrome.textPrompt = IntegratedTextPrompt(title: title, placeholder: value, text: text, limit: limit,
                                                             allowsEmpty: allowsEmpty) { result in
                browser.chrome.textPrompt = nil
                continuation.resume(returning: result)
            }
        }
    }
}

// MARK: - Bookmarks
extension BrowserWindowController {
    func newBookmarkFolder(parentID: String?) {
        Task {
            if let name = await TextPrompt.ask("New Bookmark Folder", value: "", in: window) {
                withAnimation(.ikago) { _ = state.createBookmarkFolder(named: name, parentID: parentID) }
            }
        }
    }

    func renameBookmarkFolder(_ id: String) {
        guard let folder = state.bookmarkFolders.first(where: { $0.id == id }) else { return }
        Task {
            if let name = await TextPrompt.ask("Rename Bookmark Folder", value: folder.name, in: window) {
                state.renameBookmarkFolder(id, to: name)
            }
        }
    }

    func editBookmark(_ bookmark: Bookmark) { chrome.bookmarkToEdit = bookmark }

    func deleteBookmarkItems(_ items: Set<BookmarkItem>, then done: (() -> Void)?) {
        let reach = state.bookmarkReach(of: items)
        guard !reach.isEmpty else { return }
        let delete = { [weak self] in
            withAnimation(.ikago) { self?.state.removeBookmarkItems(items) }
            done?()
        }
        guard !reach.isSingle, let window else { return delete() }
        let alert = NSAlert()
        alert.messageText = "Delete \(reach.summary)?"
        alert.informativeText = (reach.folders.isEmpty ? "" : "A folder goes with its subfolders and everything in them. ")
            + "This can't be undone. It changes only Ikago: imported bookmarks are copies, so Safari and other browsers keep theirs. Open tabs stay."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { delete() } }
    }

    func openBookmarks(_ bookmarks: [Bookmark]) {
        let pages = bookmarks.filter { AddressResolver.isWebURL($0.url) }
        guard !pages.isEmpty else { return }
        let open = { [weak self] in
            guard let self else { return }
            dismissCommandPalette()
            chrome.showDownloads = false
            withAnimation(.ikago) {
                let tabs = pages.compactMap { self.state.openBookmark($0, forceNewTab: true) }
                if let first = tabs.first { self.state.select(first.id) }
            }
            window?.makeKeyAndOrderFront(nil)
        }
        guard pages.count > Self.manyTabs, let window else { return open() }
        let alert = NSAlert()
        alert.messageText = "Open \(pages.count) Tabs?"
        alert.informativeText = "Each bookmark opens in a tab of its own."
        alert.addButton(withTitle: "Open Tabs")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { open() } }
    }

    /// Opening more bookmarks than this at once asks first.
    private static let manyTabs = 20

    @objc func toggleBookmarksBar(_ sender: Any?) {
        withAnimation(.ikago) { state.showsBookmarksBar.toggle() }
    }
}

// MARK: - Spaces
extension BrowserWindowController {
    func setSpaceShared(_ id: UUID, shared: Bool) {
        guard let index = state.spaces.firstIndex(where: { $0.id == id }), state.spaces[index].isolated != !shared else { return }
        let active = state.activeTabID.flatMap(state.tab)?.spaceID == id ? state.activeTabID : nil
        if active != nil { state.activeTabID = nil }
        let ids = state.tabs.filter { $0.spaceID == id }.map(\.id)
        for tabID in ids { content.controller(for: tabID)?.hibernate() }
        state.spaces[index].isolated = !shared
        if let active { state.activeTabID = active }
        state.scheduleSave()
    }
}

// MARK: - Selection
/// Several tabs picked together (`TabClick`, `ChromeModel.selectedTabIDs`): what their menu does with them all.
extension BrowserWindowController {
    func tabSelection(including id: String) -> [String] { TabClick.group(including: id, state: state, chrome: chrome) }

    func moveTabsToNewWindow(_ ids: [String]) {
        chrome.selectedTabIDs = []
        BrowserWindows.moveToNewWindow(ids, from: self)
    }

    func closeTabs(_ ids: [String]) {
        chrome.selectedTabIDs = []
        for id in ids { closeTab(id) }
    }

    func moveTabs(_ ids: [String], toFolder folderID: String?) {
        chrome.selectedTabIDs = []
        for id in ids { state.moveToFolder(id, folderID: folderID) }
    }

    /// A new group holding the tabs, named by the person.
    func newFolder(withTabs ids: [String]) {
        Task {
            guard let name = await TextPrompt.ask("New Group", value: "", in: window) else { return }
            let folder = state.createFolder(named: name, with: ids.first)
            for id in ids.dropFirst() { state.moveToFolder(id, folderID: folder.id) }
            chrome.selectedTabIDs = []
        }
    }
}

// MARK: - Files
extension BrowserWindowController {
    func openDroppedFiles(_ urls: [URL]) {
        let files = urls.filter { AddressResolver.isLocalFileURL($0.absoluteString) }
        guard let first = files.first else { return }
        dismissCommandPalette()
        // Preserve pinned pages through the shared address-navigation guard.
        open(first.absoluteString, inNewTab: false)
        for file in files.dropFirst() { _ = state.newTab(url: file.absoluteString, select: false) }
        window?.makeKeyAndOrderFront(nil)
    }
}
