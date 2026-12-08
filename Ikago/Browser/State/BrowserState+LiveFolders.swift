import Foundation

/// Live folders: groups that fill themselves from a source (`LiveSource`) with one tab per entry, unloaded until opened,
/// newest first. New entries are unread (`LiveItemMark`) until their tab is chosen. An entry the source drops goes unless
/// the person opened it; taking a tab out of the folder keeps it as an ordinary tab.
extension BrowserState {
    // MARK: Making and changing

    @discardableResult
    func createLiveFolder(_ source: LiveSource) -> TabFolder {
        let name = source.kind.isGitHub ? source.kind.folderName : AddressResolver.hostname(source.target)
        var folder = createFolder(named: name.isEmpty ? source.kind.folderName : name)
        folder.live = source
        if let index = folders.firstIndex(where: { $0.id == folder.id }) { folders[index].live = source }
        scheduleSave()
        startLiveFolderTimer()
        Task { await refreshLiveFolder(folder.id) }
        return folder
    }

    /// Edit Source: another source empties the folder of its unopened items and fills it again.
    func setLiveSource(_ id: String, to source: LiveSource) {
        guard let index = folders.firstIndex(where: { $0.id == id }), var current = folders[index].live else { return }
        if current.kind != source.kind || current.target != source.target {
            current = source
            removeUnopenedLiveItems(in: id, keeping: [])
            folders[index].live = current
            liveFolders.forget(id)
            scheduleSave()
        }
        Task { await refreshLiveFolder(id) }
    }

    /// Convert to Regular Folder: its items become ordinary tabs and nothing refreshes any more.
    func convertLiveFolder(_ id: String) {
        guard let index = folders.firstIndex(where: { $0.id == id }), folders[index].live != nil else { return }
        folders[index].live = nil
        for tab in tabs where tab.folderID == id { tab.liveItem = nil }
        liveFolders.forget(id)
        scheduleSave()
    }

    /// How many of a live folder's items are not looked at yet.
    func unreadCount(in folder: TabFolder) -> Int {
        folder.live == nil ? 0 : tabs.filter { $0.folderID == folder.id && $0.liveItem?.unread == true }.count
    }

    // MARK: Refreshing

    /// Starts the timer that refreshes every live folder of this window, if it isn't running. It lives as long as the window.
    func startLiveFolderTimer() {
        guard liveFolders.timer == nil, !isPreview, !isPrivate else { return }
        liveFolders.timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            while await Self.refreshTick(self) { try? await Task.sleep(for: LiveFolderRuntime.interval) }
        }
    }

    /// One round of the timer; false once the window is gone. It holds the window only while it runs.
    private static func refreshTick(_ state: BrowserState?) async -> Bool {
        guard let state, !state.isFrozen else { return false }
        for folder in state.folders where folder.live != nil { await state.refreshLiveFolder(folder.id) }
        return true
    }

    /// Fetches the folder's source and brings its items in. A refresh already running is waited for, not repeated; with
    /// `minimumAge`, a folder refreshed more recently is left alone. A failure only sets the folder's warning.
    func refreshLiveFolder(_ id: String, minimumAge: TimeInterval = 0) async {
        guard !isFrozen, let source = folders.first(where: { $0.id == id })?.live else { return }
        if let running = liveFolders.inFlight[id] { return await running.value }
        if let last = liveFolders.refreshed[id], Date().timeIntervalSince(last) < minimumAge { return }
        let security = BrowserSecurity.shared.preferences
        let blocksHTTP: @Sendable (URL) -> Bool = {
            $0.scheme?.lowercased() == "http" && security.forceHTTPS == true && !security.allowsHTTP(host: $0.host ?? "")
        }
        let token = source.kind.isGitHub ? GitHubAccess.token : nil
        let task = Task { [weak self] in
            let result: Result<LiveFetch, any Error>
            do { result = .success(try await LiveFolderFetcher.fetch(source, token: token, blocksHTTP: blocksHTTP)) }
            catch { result = .failure(error) }
            self?.finishLiveRefresh(id, asked: source, result)
        }
        liveFolders.inFlight[id] = task
        await task.value
    }

    private func finishLiveRefresh(_ id: String, asked: LiveSource, _ result: Result<LiveFetch, any Error>) {
        // The source was changed or the folder converted while the request ran: its answer is for something else.
        guard let index = folders.firstIndex(where: { $0.id == id }), let current = folders[index].live,
              current.kind == asked.kind, current.target == asked.target else { return liveFolders.finished(id, error: nil) }
        switch result {
        case .success(let fetch):
            mergeLiveItems(fetch, into: id)
            liveFolders.finished(id, error: nil)
        case .failure(let error):
            liveFolders.finished(id, error: (error as? LiveFolderError)?.message ?? "The request failed.")
        }
    }

    // MARK: Items

    /// Brings `fetch`'s items into the folder: unseen ones are added unread, unopened ones the source dropped are removed,
    /// and the folder's items are put in the source's order (the person's own tabs in it keep their places).
    func mergeLiveItems(_ fetch: LiveFetch, into id: String) {
        guard let folderIndex = folders.firstIndex(where: { $0.id == id }), var source = folders[folderIndex].live else { return }
        let items = fetch.items.prefix(LiveSource.maxItems)
        let known = Set(tabs.compactMap { $0.folderID == id ? $0.liveItem?.id : nil })
        var seen = Set(source.seen ?? [])
        var added: [String] = []
        for item in items where !known.contains(item.id) && !seen.contains(item.id) && tabs.count < Session.maxTabs {
            let tab = TabItem(url: item.url, title: item.title, spaceID: folders[folderIndex].spaceID, folderID: id)
            tab.isHibernating = true
            tab.liveItem = LiveItemMark(id: item.id, unread: true)
            tabs.append(tab)
            seen.insert(item.id)
            added.append(item.id)
        }
        removeUnopenedLiveItems(in: id, keeping: Set(items.map(\.id)))
        for item in items {
            // A title the source corrected, on a tab nobody opened.
            if let tab = tabs.first(where: { $0.folderID == id && $0.liveItem?.id == item.id }), tab.liveItem?.kept != true, tab.title != item.title { tab.title = item.title }
        }
        orderLiveItems(in: id, by: items.map(\.id))
        source.seen = Array((added + (source.seen ?? [])).prefix(LiveSource.maxSeen))
        if let address = fetch.feedAddress, address.utf8.count <= LiveSource.maxLength { source.target = address }
        folders[folderIndex].live = source
        scheduleSave()
    }

    /// Removes the folder's items that were never opened and aren't in `ids` (the source dropped them).
    private func removeUnopenedLiveItems(in id: String, keeping ids: Set<String>) {
        tabs.removeAll { tab in
            guard tab.folderID == id, let mark = tab.liveItem, mark.kept != true, !ids.contains(mark.id) else { return false }
            return tab.id != activeTabID
        }
    }

    /// Puts the folder's items in the order of `ids` (the rest, opened ones the source dropped, after them in the order they
    /// had), in the places those tabs already take in the list.
    private func orderLiveItems(in id: String, by ids: [String]) {
        let rank = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let slots = tabs.indices.filter { tabs[$0].folderID == id && tabs[$0].liveItem != nil }
        let ordered = slots.map { tabs[$0] }.enumerated().sorted { first, second in
            let a = rank[first.element.liveItem?.id ?? ""] ?? Int.max, b = rank[second.element.liveItem?.id ?? ""] ?? Int.max
            return a != b ? a < b : first.offset < second.offset
        }.map(\.element)
        var next = tabs
        for (slot, tab) in zip(slots, ordered) { next[slot] = tab }
        if next.map(\.id) != tabs.map(\.id) { tabs = next }
    }
}
