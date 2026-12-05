import Foundation

// MARK: - Folders and bookmarks together
// Batch actions work on a mixed set of folders and bookmarks (the Bookmarks page's selection, a folder's menu).
extension BrowserState {
    /// Everything `items` cover, which is what deleting them takes. Unknown ids are ignored.
    func bookmarkReach(of items: Set<BookmarkItem>) -> BookmarkReach {
        let children = Dictionary(grouping: bookmarkFolders, by: \.parentID)
        let known = Set(bookmarkFolders.map(\.id))
        var reach = BookmarkReach()
        var pending = items.compactMap { item -> String? in
            if case .folder(let id) = item, known.contains(id) { id } else { nil }
        }
        while let id = pending.popLast() {
            guard reach.folders.insert(id).inserted else { continue }
            pending += (children[id] ?? []).map(\.id)
        }
        for bookmark in bookmarks where items.contains(.bookmark(bookmark.id)) || (bookmark.folderID.map(reach.folders.contains) ?? false) {
            reach.bookmarks.insert(bookmark.id)
        }
        return reach
    }

    /// The bookmarks `items` cover, in the order every list shows them.
    func bookmarksToOpen(from items: Set<BookmarkItem>) -> [Bookmark] {
        let reach = bookmarkReach(of: items)
        return bookmarks.filter { reach.bookmarks.contains($0.id) }
    }

    /// Deletes the items, the folders' subfolders and the bookmarks inside them in one change (one save, one redraw).
    func removeBookmarkItems(_ items: Set<BookmarkItem>) {
        let reach = bookmarkReach(of: items)
        guard !reach.isEmpty else { return }
        bookmarks.removeAll { reach.bookmarks.contains($0.id) }
        bookmarkFolders.removeAll { reach.folders.contains($0.id) }
        scheduleSave()
    }

    /// Whether the items can all go into `folderID` (nil: the Bookmarks Bar): a folder never goes into itself or one of
    /// its own folders, and the tree stays within its depth.
    func canMoveBookmarkItems(_ items: Set<BookmarkItem>, to folderID: String?) -> Bool {
        guard folderID == nil || bookmarkFolders.contains(where: { $0.id == folderID }) else { return false }
        let lineage = bookmarkFolderLineage(folderID)
        for case .folder(let id) in outermost(items) {
            if lineage.contains(id) || lineage.count + subtreeDepth(id) >= 30 { return false }
        }
        return true
    }

    /// Moves the items into `folderID`, or none of them when one can't go there (`canMoveBookmarkItems`). A folder
    /// takes what is inside it along; a bookmark picked as well as its folder stays in it.
    func moveBookmarkItems(_ items: Set<BookmarkItem>, to folderID: String?) {
        guard canMoveBookmarkItems(items, to: folderID) else { return }
        let moving = outermost(items)
        guard !moving.isEmpty else { return }
        for index in bookmarks.indices where moving.contains(.bookmark(bookmarks[index].id)) { bookmarks[index].folderID = folderID }
        for index in bookmarkFolders.indices where moving.contains(.folder(bookmarkFolders[index].id)) { bookmarkFolders[index].parentID = folderID }
        scheduleSave()
    }

    /// Orders a folder's folders and bookmarks by name (nil: the Bookmarks Bar). Everything else keeps its place.
    func sortBookmarkFolder(_ folderID: String?) {
        func sort<T>(_ list: inout [T], inFolder: (T) -> Bool, name: (T) -> String) {
            let slots = list.indices.filter { inFolder(list[$0]) }
            let sorted = slots.map { list[$0] }.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
            for (slot, item) in zip(slots, sorted) { list[slot] = item }
        }
        sort(&bookmarkFolders, inFolder: { $0.parentID == folderID }, name: { $0.name })
        sort(&bookmarks, inFolder: { $0.folderID == folderID }, name: { $0.title.isEmpty ? $0.url : $0.title })
        scheduleSave()
    }

    /// The existing items that aren't inside another picked folder: moving that folder moves them.
    private func outermost(_ items: Set<BookmarkItem>) -> Set<BookmarkItem> {
        var picked = Set<String>()
        for case .folder(let id) in items { picked.insert(id) }
        let parents = Dictionary(bookmarkFolders.map { ($0.id, $0.parentID) }) { first, _ in first }
        let owners = Dictionary(bookmarks.map { ($0.id, $0.folderID) }) { first, _ in first }
        return items.filter { item in
            var parent: String
            switch item {
            case .folder(let id):
                guard let above = parents[id] else { return false }
                guard let above else { return true }
                parent = above
            case .bookmark(let id):
                guard let owner = owners[id] else { return false }
                guard let owner else { return true }
                parent = owner
            }
            for _ in 0...BookmarkFolder.maxDepth {
                if picked.contains(parent) { return false }
                guard let above = parents[parent] ?? nil else { return true }
                parent = above
            }
            return true
        }
    }
}
