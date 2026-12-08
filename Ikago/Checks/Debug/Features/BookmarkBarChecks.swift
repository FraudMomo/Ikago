#if DEBUG
import AppKit
import UniformTypeIdentifiers

/// Folder persistence and the geometry of the two bookmark surfaces, using disposable state.
@MainActor
enum BookmarkBarChecks {
    static func seed(_ browser: BrowserWindowController) {
        let state = browser.state
        browser.dismissCommandPalette()
        state.tabs = []; state.folders = []; state.splits = []; state.bookmarks = []; state.bookmarkFolders = []
        _ = state.newTab(url: InternalPage.bookmarks.url)
        for page in [InternalPage.history, .downloads, .settings] {
            if let tab = state.newTab(url: page.url, select: false) { state.togglePin(tab.id) }
        }
        let work = state.createBookmarkFolder(named: "Research")!
        let docs = state.createBookmarkFolder(named: "Documentation", parentID: work.id)!
        _ = state.createBookmarkFolder(named: "Reading")
        state.bookmarks = [
            Bookmark(url: "https://developer.apple.com", title: "Apple Developer"),
            Bookmark(url: "https://webkit.org", title: "WebKit"),
            Bookmark(url: "https://swift.org", title: "Swift", folderID: work.id),
            Bookmark(url: "https://developer.apple.com/documentation", title: "Documentation", folderID: docs.id),
            Bookmark(url: "https://wikipedia.org", title: "Wikipedia")
        ]
        state.showsBookmarksBar = true
    }

    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST bookmarkbar \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let directory = SessionStore.testDirectory.appending(path: "BookmarkFolderChecks")
        let store = SessionStore(directory: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BrowserState(store: store)
        check(model.bookmarkFolders.isEmpty && !model.showsBookmarksBar, "older profiles keep bookmarks at the root and the bar opt-in")
        let parent = model.createBookmarkFolder(named: "Work")!
        let child = model.createBookmarkFolder(named: "Docs", parentID: parent.id)!
        let grandchild = model.createBookmarkFolder(named: "API", parentID: child.id)!
        model.bookmarks = [Bookmark(url: "https://example.org/docs", title: "Docs", folderID: child.id)]
        model.showsBookmarksBar = true; model.sidebarBookmarksExpanded = true
        model.saveNow()
        let restored = BrowserState(store: store)
        check(restored.bookmarkFolders == model.bookmarkFolders && restored.bookmarks == model.bookmarks,
              "nested folders and bookmark membership survive relaunch")
        check(restored.showsBookmarksBar && restored.sidebarBookmarksExpanded,
              "independent surface preferences survive relaunch")
        model.removeBookmarkFolder(child.id)
        check(model.bookmarks.first?.folderID == parent.id
              && model.bookmarkFolders.first(where: { $0.id == grandchild.id })?.parentID == parent.id,
              "removing a folder retains bookmarks and nested folders one level up")
        model.moveBookmark(model.bookmarks[0].id, to: nil)
        check(model.bookmarks(in: nil).count == 1, "bookmarks can move back onto the bar")
        var invalid = model.snapshot()
        invalid.bookmarkFolders = [BookmarkFolder(id: "cycle", name: "Cycle", parentID: "cycle")]
        check((try? invalid.validate()) == nil, "cyclic folder trees cannot be persisted")
        var old = model.snapshot(); old.bookmarkFolders = nil
        check((try? old.validate()) != nil, "old sessions without bookmark folder metadata remain valid")
        // Dragging: a bookmark lands before another one in a folder or last in it; a folder goes inside another, but
        // never into itself or one of its own.
        let a = Bookmark(url: "https://a.example", title: "A"), b = Bookmark(url: "https://b.example", title: "B"),
            c = Bookmark(url: "https://c.example", title: "C")
        model.bookmarks += [a, b, c]
        model.placeBookmark(c.id, in: nil, before: a.id)
        check(model.bookmarks(in: nil).map(\.title).suffix(3) == ["C", "A", "B"], "a dragged bookmark lands before the one it's dropped on")
        model.placeBookmark(c.id, in: nil)
        check(model.bookmarks(in: nil).last?.id == c.id, "dropped on the list itself, it goes last")
        model.placeBookmark(a.id, in: parent.id)
        check(model.bookmarks(in: parent.id).last?.id == a.id && !model.bookmarks(in: nil).contains { $0.id == a.id },
              "dropped on a folder, it moves inside")
        let inner = model.createBookmarkFolder(named: "Inner", parentID: parent.id)!
        model.placeBookmarkFolder(parent.id, in: inner.id)
        check(model.bookmarkFolders.first { $0.id == parent.id }?.parentID == nil, "a folder never moves into its own folder")
        model.placeBookmarkFolder(parent.id, in: parent.id)
        check(model.bookmarkFolders.first { $0.id == parent.id }?.parentID == nil, "nor into itself")
        let side = model.createBookmarkFolder(named: "Side")!
        model.placeBookmarkFolder(inner.id, in: side.id)
        check(model.bookmarkChildren(of: side.id).map(\.id) == [inner.id], "a folder moves into another folder")
        model.placeBookmarkFolder(side.id, in: nil, before: parent.id)
        check(model.bookmarkChildren(of: nil).first?.id == side.id, "and before another folder")
        // A drop from the Bookmarks Bar carries the bookmark in an item provider: its type must be declared in
        // Info.plist (an undeclared one matches no drop target), and the bookmark lands where the drop says.
        check(UTType.ikagoBookmark.isDeclared, "bookmark drags have a declared type")
        let provider = NSItemProvider()
        provider.register(BookmarkDrag(id: c.id))
        check(provider.hasItemConformingToTypeIdentifier(UTType.ikagoBookmark.identifier), "a bookmark drag carries its type")
        _ = BookmarkPlacement(folderID: nil, before: b.id).perform([provider], state: model, chrome: nil)
        try? await Task.sleep(for: .milliseconds(400))
        check(model.bookmarks(in: nil).map(\.title).suffix(2) == ["C", "B"], "a dropped bookmark lands before the one after the drop")

        let original = browser.state.snapshot(), size = browser.window?.contentView?.frame.size
        defer {
            browser.state.apply(original)
            if let size { browser.window?.setContentSize(size) }
        }
        seed(browser)
        let state = browser.state
        state.glassLevel = .off; state.showsBookmarksBar = true
        state.sidebarBookmarksExpanded = true
        browser.window?.setContentSize(NSSize(width: 1100, height: 750))
        try? await Task.sleep(for: .milliseconds(500))
        check(LayoutChecks.frames["bookmarks-drawer"].map { $0.maxY <= 751 && $0.width <= state.sidebarWidth } == true,
              "expanded sidebar bookmarks stay inside the sidebar")
        // On the Bookmarks page a row dragged to a new place moves there, and one let go over a folder goes inside it.
        if let reorder = BookmarkReorder.latest, let wikipedia = state.bookmarks.first(where: { $0.title == "Wikipedia" }),
           let webkit = state.bookmarks.first(where: { $0.title == "WebKit" }),
           let reading = state.bookmarkFolders.first(where: { $0.name == "Reading" }),
           let top = reorder.frame(of: .bookmark(state.bookmarks(in: nil)[0].id)), let from = reorder.frame(of: .bookmark(wikipedia.id)),
           let folder = reorder.frame(of: .folder(reading.id)) {
            await drag(.bookmark(wikipedia.id), in: reorder, from: CGPoint(x: from.midX, y: from.midY), to: CGPoint(x: top.midX, y: top.midY + 4))
            check(state.bookmarks(in: nil).first?.id == wikipedia.id, "a row dragged up takes the first place")
            if let row = reorder.frame(of: .bookmark(webkit.id)) {
                await drag(.bookmark(webkit.id), in: reorder, from: CGPoint(x: row.midX, y: row.midY), to: CGPoint(x: folder.midX, y: folder.midY))
            }
            check(state.bookmarks(in: reading.id).contains { $0.id == webkit.id }, "a row let go over a folder goes inside it")
        } else {
            check(false, "the Bookmarks page shows its rows")
        }
        print("IKTEST bookmarkbarchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }

    /// Drags `item` as a pointer would, in steps, and lets go once it has landed.
    private static func drag(_ item: BookmarkItem, in reorder: BookmarkReorder, from: CGPoint, to: CGPoint) async {
        reorder.begin(item, at: from)
        for step in 1...12 {
            let t = CGFloat(step) / 12
            reorder.move(to: CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
            try? await Task.sleep(for: .milliseconds(16))
        }
        reorder.end()
        try? await Task.sleep(for: .milliseconds(700))
    }
}
#endif
