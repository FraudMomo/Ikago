import Foundation

/// A folder or a bookmark, as lists, selections and batch actions name them.
enum BookmarkItem: Hashable {
    case folder(String)
    case bookmark(String)

    var id: String {
        switch self { case .folder(let id), .bookmark(let id): id }
    }
    var isFolder: Bool { if case .folder = self { true } else { false } }
}

/// Everything a set of items covers: the folders themselves with every folder inside them, and every bookmark that is
/// picked or sits in one of those folders. What deleting the items takes with it.
struct BookmarkReach: Equatable {
    var bookmarks = Set<String>()
    var folders = Set<String>()

    var isEmpty: Bool { bookmarks.isEmpty && folders.isEmpty }
    /// One bookmark or one empty folder: nothing to confirm.
    var isSingle: Bool { bookmarks.count + folders.count == 1 }

    /// "3 Folders and 5 Bookmarks", in the words of an alert's title.
    var summary: String {
        let parts = [(folders.count, "Folder"), (bookmarks.count, "Bookmark")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return parts.joined(separator: " and ")
    }
}

/// The folders and bookmarks picked on the Bookmarks page, by Finder's rules: Shift picks every row from the last one
/// clicked, ⌘ (or Select mode) adds or removes one.
struct BookmarkSelection: Equatable {
    private(set) var items = Set<BookmarkItem>()
    /// The row a Shift-click counts from.
    private(set) var anchor: BookmarkItem?

    var isEmpty: Bool { items.isEmpty }
    var count: Int { items.count }
    func contains(_ item: BookmarkItem) -> Bool { items.contains(item) }

    /// Shift-click: the rows from the anchor (the first row clicked when there is none) to `item`, in the list's order.
    mutating func extend(to item: BookmarkItem, in order: [BookmarkItem]) {
        let start = anchor.flatMap { order.firstIndex(of: $0) } ?? order.firstIndex(of: item)
        if let start, let end = order.firstIndex(of: item) { items.formUnion(order[min(start, end)...max(start, end)]) }
        if anchor == nil { anchor = item }
    }

    /// ⌘-click, or a click in Select mode.
    mutating func toggle(_ item: BookmarkItem) {
        if items.remove(item) == nil { items.insert(item) }
        anchor = item
    }

    /// A plain click opens a row and ends the selection.
    mutating func end(at item: BookmarkItem? = nil) {
        items = []
        anchor = item
    }

    mutating func pick(_ more: Set<BookmarkItem>) { items.formUnion(more) }
    mutating func drop(_ fewer: Set<BookmarkItem>) { items.subtract(fewer) }
    /// Keeps only what still exists.
    mutating func keep(_ known: Set<BookmarkItem>) { if !items.isSubset(of: known) { items.formIntersection(known) } }
}
