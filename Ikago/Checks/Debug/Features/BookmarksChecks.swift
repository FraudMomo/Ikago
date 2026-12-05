#if DEBUG
import AppKit

/// The Bookmarks page and the state under it: folders and bookmarks are picked, moved and deleted together, a folder
/// goes with everything in it after a confirmation, and a folder never goes into itself or one of its own folders.
/// `bookmarkschecks:<dir>` also saves screenshots of the page there, in light and dark.
@MainActor
enum BookmarksChecks {
    private final class Report {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST bookmarks \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
    }

    /// Work ▸ (Docs ▸ API, Notes), Reading; bookmarks at the top, in each folder and on the bar.
    @MainActor private struct Fixture {
        var work = "", docs = "", api = "", notes = "", reading = ""
        var top = "", wiki = "", guide = "", reference = "", endpoints = "", essay = "", spare = ""

        init(_ state: BrowserState) {
            state.bookmarkFolders = []; state.bookmarks = []
            func folder(_ name: String, in parent: String? = nil) -> String { state.createBookmarkFolder(named: name, parentID: parent)?.id ?? "" }
            work = folder("Work"); docs = folder("Docs", in: work); api = folder("API", in: docs)
            notes = folder("Notes", in: work); reading = folder("Reading")
            func mark(_ title: String, _ folder: String?) -> String {
                let bookmark = Bookmark(url: "https://\(title.lowercased()).example/", title: title, folderID: folder)
                state.bookmarks.append(bookmark)
                return bookmark.id
            }
            top = mark("Top", nil); wiki = mark("Wiki", work); guide = mark("Guide", docs); reference = mark("Reference", docs)
            endpoints = mark("Endpoints", api); essay = mark("Essay", reading); spare = mark("Spare", nil)
        }
    }

    static func run(_ c: BrowserWindowController, shots: String) async {
        let report = Report()
        stateChecks(report)
        await confirmationChecks(c, report)
        for mode in [ColorMode.light, .dark] { await pageChecks(c, report, mode: mode, shots: shots) }
        print("IKTEST bookmarkschecks \(report.failures == 0 ? "PASS" : "FAIL") failures=\(report.failures)")
    }

    // MARK: State

    private static func stateChecks(_ report: Report) {
        let check = report.check
        let directory = SessionStore.testDirectory.appending(path: "BookmarksChecks-\(UUID())")
        let store = SessionStore(directory: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let state = BrowserState(store: store)
        defer { state.saveTask?.cancel() }
        func titles(in folder: String?) -> [String] { state.bookmarks(in: folder).map(\.title) }

        var f = Fixture(state)
        let reach = state.bookmarkReach(of: [.folder(f.work)])
        check(reach.folders == [f.work, f.docs, f.api, f.notes] && reach.bookmarks == [f.wiki, f.guide, f.reference, f.endpoints],
              "a folder reaches its subfolders and every bookmark inside them")
        check(reach.summary == "4 Folders and 4 Bookmarks" && !reach.isSingle, "the reach reads as counts for the confirmation")
        check(state.bookmarkReach(of: [.folder(f.work), .bookmark(f.guide), .bookmark("missing")]) == reach,
              "a bookmark picked with its folder is counted once, and unknown ids are ignored")
        var picks = BookmarkSelection()
        let order: [BookmarkItem] = [.folder(f.work), .folder(f.reading), .bookmark(f.top), .bookmark(f.spare)]
        picks.extend(to: .bookmark(f.top), in: order)
        picks.extend(to: .folder(f.work), in: order)
        check(picks.items == [.folder(f.work), .folder(f.reading), .bookmark(f.top)], "Shift-click picks a range across folders and bookmarks")
        picks.toggle(.folder(f.reading))
        check(picks.items == [.folder(f.work), .bookmark(f.top)] && picks.anchor == .folder(f.reading), "⌘-click takes one row out of the selection")
        check(state.bookmarkReach(of: [.folder(f.notes)]).isSingle && state.bookmarkReach(of: [.bookmark(f.top)]).isSingle,
              "one empty folder or one bookmark needs no confirmation")
        check(state.bookmarksToOpen(from: [.folder(f.work)]).map(\.title) == ["Wiki", "Guide", "Reference", "Endpoints"],
              "Open All takes every bookmark in a folder and its subfolders, in list order")

        // Deleting a folder that has things in it.
        state.removeBookmarkItems([.folder(f.work)])
        check(state.bookmarkFolders.map(\.id) == [f.reading] && titles(in: nil) == ["Top", "Spare"] && titles(in: f.reading) == ["Essay"],
              "deleting a non-empty folder removes its subfolders and their bookmarks and nothing else")
        check(state.bookmarks.count == 3, "no bookmark of a deleted folder is left over, on the bar or anywhere")
        state.saveNow()
        let restored = BrowserState(store: store)
        defer { restored.saveTask?.cancel() }
        check(restored.bookmarkFolders == state.bookmarkFolders && restored.bookmarks == state.bookmarks, "the deletion survives relaunch")
        check((try? state.snapshot().validate()) != nil, "what is left is a valid session")

        // A mixed pick: a folder with its contents and a bookmark elsewhere, one change.
        f = Fixture(state)
        state.removeBookmarkItems([.folder(f.reading), .bookmark(f.top), .bookmark(f.wiki)])
        check(state.bookmarkFolders.count == 4 && !state.bookmarks.contains { [f.top, f.wiki, f.essay].contains($0.id) }
              && state.bookmarks.count == 4, "folders and bookmarks picked together are deleted together")
        f = Fixture(state)
        state.removeBookmarkItems([.folder(f.docs), .bookmark(f.guide), .bookmark(f.endpoints)])
        check(state.bookmarkFolders.map(\.id) == [f.work, f.notes, f.reading] && titles(in: f.docs).isEmpty && state.bookmarks.count == 4,
              "a folder picked with bookmarks inside it takes them along once")

        // Moving: never into itself or one of its own folders.
        f = Fixture(state)
        func parent(_ id: String) -> String?? { state.bookmarkFolders.first { $0.id == id }.map(\.parentID) }
        check(!state.canMoveBookmarkItems([.folder(f.work)], to: f.work) && !state.canMoveBookmarkItems([.folder(f.work)], to: f.docs)
              && !state.canMoveBookmarkItems([.folder(f.work)], to: f.api), "a folder can't go into itself or any folder inside it")
        check(state.canMoveBookmarkItems([.folder(f.work)], to: f.reading) && state.canMoveBookmarkItems([.folder(f.api)], to: nil),
              "a folder can go to another branch or to the bar")
        state.moveBookmarkItems([.folder(f.work)], to: f.api)
        check(parent(f.work) == .some(nil) && parent(f.docs) == .some(f.work), "an impossible move changes nothing")
        state.moveBookmarkItems([.bookmark(f.top), .folder(f.work)], to: f.api)
        check(state.bookmarks.first { $0.id == f.top }?.folderID == nil && parent(f.work) == .some(nil),
              "one folder that can't go there stops the whole mixed move")
        check(!state.canMoveBookmarkItems([.folder(f.notes)], to: "missing"), "a folder that doesn't exist is no target")
        state.moveBookmarkItems([.folder(f.reading), .bookmark(f.top), .bookmark(f.essay)], to: f.notes)
        check(parent(f.reading) == .some(f.notes) && state.bookmarks.first { $0.id == f.top }?.folderID == f.notes
              && state.bookmarks.first { $0.id == f.essay }?.folderID == f.reading,
              "a mixed move takes a folder and a bookmark along, and a bookmark picked with its folder stays in it")
        state.moveBookmarkItems([.folder(f.api), .bookmark(f.guide)], to: nil)
        check(parent(f.api) == .some(nil) && state.bookmarks.first { $0.id == f.guide }?.folderID == nil
              && titles(in: f.api) == ["Endpoints"], "folders and bookmarks move to the Bookmarks Bar together")
        // The tree's depth stays within what a session can hold.
        var deepest: String?
        for index in 0..<29 { deepest = state.createBookmarkFolder(named: "Level \(index)", parentID: deepest)?.id ?? deepest }
        check(!state.canMoveBookmarkItems([.folder(f.work)], to: deepest), "a folder doesn't go where the tree would grow too deep")
        state.moveBookmarkItems([.folder(f.work)], to: deepest)
        check((try? state.snapshot().validate()) != nil, "every move leaves a valid session")

        // Renaming and order.
        f = Fixture(state)
        state.renameBookmarkFolder(f.work, to: "  Projects ")
        check(state.bookmarkFolders.first { $0.id == f.work }?.name == "Projects", "renaming trims the name")
        state.renameBookmarkFolder(f.work, to: "   ")
        check(state.bookmarkFolders.first { $0.id == f.work }?.name == "Projects", "a blank name is refused")
        for name in ["charlie", "Alpha", "bravo"] {
            state.bookmarks.append(Bookmark(url: "https://\(name).example/", title: name, folderID: f.notes))
        }
        state.sortBookmarkFolder(f.notes)
        check(titles(in: f.notes) == ["Alpha", "bravo", "charlie"], "Sort by Name orders a folder's bookmarks")
        state.sortBookmarkFolder(f.work)
        check(state.bookmarkChildren(of: f.work).map(\.name) == ["Docs", "Notes"] && state.bookmarkChildren(of: nil).first?.name == "Projects",
              "sorting a folder keeps other folders where they are")
        state.removeBookmarkFolder(f.docs)
        check(parent(f.api) == .some(f.work) && titles(in: f.work).contains("Guide"),
              "Remove Folder, Keep Bookmarks still lifts what is inside it")
    }

    // MARK: Confirmation

    private static func confirmationChecks(_ c: BrowserWindowController, _ report: Report) async {
        let check = report.check
        let state = c.state, saved = state.snapshot()
        defer { state.apply(saved) }
        state.tabs = []; state.folders = []; state.splits = []
        _ = state.newTab(url: InternalPage.bookmarks.url)
        var f = Fixture(state)
        func text(of sheet: NSWindow?) -> String { sheet.map { labels(in: $0.contentView).joined(separator: " | ") } ?? "" }
        func press(_ title: String, in sheet: NSWindow?) {
            (buttons(in: sheet?.contentView).first { $0.title == title })?.performClick(nil)
        }

        var removed = false
        c.deleteBookmarkItems([.folder(f.work)]) { removed = true }
        try? await Task.sleep(for: .milliseconds(400))
        let sheet = c.window?.attachedSheet
        check(sheet != nil && !removed && state.bookmarkFolders.count == 5, "deleting a non-empty folder asks first")
        check(text(of: sheet).contains("Delete 4 Folders and 4 Bookmarks?"), "the alert says how many folders and bookmarks go: \(text(of: sheet))")
        press("Cancel", in: sheet)
        try? await Task.sleep(for: .milliseconds(400))
        check(c.window?.attachedSheet == nil && !removed && state.bookmarkFolders.count == 5 && state.bookmarks.count == 7,
              "Cancel keeps everything")
        c.deleteBookmarkItems([.folder(f.work)]) { removed = true }
        try? await Task.sleep(for: .milliseconds(400))
        press("Delete", in: c.window?.attachedSheet)
        try? await Task.sleep(for: .milliseconds(400))
        check(removed && state.bookmarkFolders.map(\.id) == [f.reading] && state.bookmarks.count == 3, "Delete removes the folder with all it holds")

        f = Fixture(state)
        c.deleteBookmarkItems([.bookmark(f.top)], then: nil)
        c.deleteBookmarkItems([.folder(f.work), .folder(f.reading), .bookmark(f.spare)], then: nil)
        try? await Task.sleep(for: .milliseconds(400))
        check(!state.bookmarks.contains { $0.id == f.top }, "one bookmark is deleted without asking")
        check(text(of: c.window?.attachedSheet).contains("Delete 5 Folders and 6 Bookmarks?"),
              "a mixed pick is counted with what is inside its folders: \(text(of: c.window?.attachedSheet))")
        press("Cancel", in: c.window?.attachedSheet)
        try? await Task.sleep(for: .milliseconds(400))

        f = Fixture(state)
        let empty = state.createBookmarkFolder(named: "Empty")!.id
        c.deleteBookmarkItems([.folder(empty)], then: nil)
        check(c.window?.attachedSheet == nil && !state.bookmarkFolders.contains { $0.id == empty }, "one empty folder is deleted without asking")

        let before = state.tabs.count
        let many = (0..<21).map { Bookmark(url: "https://many\($0).example/", title: "Many \($0)") }
        c.openBookmarks(many)
        try? await Task.sleep(for: .milliseconds(400))
        check(c.window?.attachedSheet != nil && text(of: c.window?.attachedSheet).contains("Open 21 Tabs?") && state.tabs.count == before,
              "opening many bookmarks at once asks first")
        press("Cancel", in: c.window?.attachedSheet)
        try? await Task.sleep(for: .milliseconds(300))
        check(state.tabs.count == before, "Cancel opens nothing")
    }

    // MARK: The page

    private static func pageChecks(_ c: BrowserWindowController, _ report: Report, mode appearance: ColorMode, shots: String) async {
        let check = report.check
        let state = c.state, saved = state.snapshot(), mode = state.colorMode
        defer { state.colorMode = mode; state.apply(saved) }
        state.colorMode = appearance
        state.tabs = []; state.folders = []; state.splits = []
        var f = Fixture(state)
        c.openPage(.bookmarks)
        c.window?.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(800))
        func shot(_ name: String) {
            guard !shots.isEmpty, let window = c.window, let content = window.contentView else { return }
            _ = PeekShot.measure(content, window: window, save: "\(shots)/\(name)-\(appearance.rawValue).png")
        }
        func settle() async { try? await Task.sleep(for: .milliseconds(450)) }
        func shown(_ name: String) -> Bool { LayoutChecks.isPresent(name) }
        /// A click sent to the window at the middle of a recorded view: no pointer moves.
        func click(_ name: String) -> Bool {
            guard let frame = LayoutChecks.frames[name], let window = c.window, let root = window.contentView else { return false }
            let local = NSPoint(x: frame.midX, y: root.isFlipped ? frame.midY : root.bounds.height - frame.midY)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: root.convert(local, to: nil), modifierFlags: [],
                                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                  context: nil, eventNumber: 1, clickCount: 1, pressure: 1) { window.sendEvent(event) }
            }
            return true
        }
        func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: c.window?.windowNumber ?? 0, context: nil, characters: characters,
                                                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) {
                    NSApp.postEvent(event, atStart: false)
                }
            }
        }
        func alert() async -> String {
            try? await Task.sleep(for: .milliseconds(500))
            return labels(in: c.window?.attachedSheet?.contentView).joined(separator: " ")
        }
        func answer(_ title: String) async {
            (buttons(in: c.window?.attachedSheet?.contentView).first { $0.title == title })?.performClick(nil)
            try? await Task.sleep(for: .milliseconds(500))
        }

        let rows = [f.work, f.reading, f.top, f.spare].map { "bookmark-row-\($0)" }
        check(rows.allSatisfy(shown), "the page lists the folders and bookmarks of the bar (\(appearance.rawValue))")
        shot("page")

        // Pick a folder and a bookmark in Select mode, then everything with ⌘A.
        check(click("bookmarks-select"), "the Select button answers")
        await settle()
        check(click("bookmark-row-\(f.work)") && click("bookmark-row-\(f.top)"), "a folder and a bookmark can be picked")
        await settle()
        shot("selected")
        key(51, "\u{7F}")
        let picked = await alert()
        check(picked.contains("Delete 4 Folders and 5 Bookmarks?"), "the picked folder and bookmark are one selection, counted with what is inside: \(picked)")
        if !shots.isEmpty { saveScreen(of: c.window, to: "\(shots)/confirm-\(appearance.rawValue).png") }
        await answer("Cancel")
        check(state.bookmarkFolders.count == 5 && state.bookmarks.count == 7, "Cancel in the alert keeps everything")
        // Select All, the button and ⌘A alike (Edit ▸ Select All reaches the page only in the active app, which a check's
        // isn't always, so the button stands in for it here).
        check(click("bookmarks-select-all"), "the Select All button answers")
        await settle()
        key(51, "\u{7F}")
        let all = await alert()
        check(all.contains("Delete 5 Folders and 7 Bookmarks?"), "Select All picks every row, folders included: \(all)")
        await answer("Cancel")
        key(53, "\u{1B}")
        await settle()
        key(51, "\u{7F}")
        check(await alert().isEmpty, "Escape ended the selection: Delete has nothing to delete")

        // Delete a folder with the keyboard: confirm, then all of it goes.
        check(click("bookmarks-select"), "Select again")
        await settle()
        check(click("bookmark-row-\(f.work)"), "pick the Work folder")
        await settle()
        key(51, "\u{7F}")
        check(await alert().contains("Delete 4 Folders and 4 Bookmarks?"), "Delete asks first for a folder with things in it")
        await answer("Delete")
        check(state.bookmarkFolders.map(\.id) == [f.reading] && state.bookmarks.count == 3,
              "the page deleted the folder with its subfolders and bookmarks")
        key(51, "\u{7F}")
        check(await alert().isEmpty, "the selection ended with the deletion")

        // Inside a folder: the path, and a way back to each level.
        f = Fixture(state)
        await settle()
        check(click("bookmark-row-\(f.work)"), "a folder opens on click")
        await settle()
        check(click("bookmark-row-\(f.docs)"), "and a folder inside it")
        await settle()
        check(shown("bookmark-crumb-bar") && shown("bookmark-crumb-\(f.work)"), "inside a folder the page shows the path to it")
        shot("folder")
        check(click("bookmark-crumb-\(f.work)"), "a folder in the path is a way back to it")
        await settle()
        check(shown("bookmark-row-\(f.notes)") && shown("bookmark-row-\(f.docs)") && !shown("bookmark-crumb-\(f.work)"), "the path's folder opened")
        check(click("bookmark-row-\(f.notes)"), "an empty folder opens")
        await settle()
        shot("empty-folder")
        _ = click("bookmark-crumb-bar")
        await settle()
    }

    // MARK: Helpers

    /// What is on screen over the window's frame, its sheet included.
    private static func saveScreen(of window: NSWindow?, to path: String) {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let window, let screen = NSScreen.screens.first,
              let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
        let frame = window.frame
        let rect = CGRect(x: frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
        guard let image = unsafeBitCast(symbol, to: Capture.self)(rect, 1, 0, 8)?.takeRetainedValue() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private static func labels(in view: NSView?) -> [String] {
        guard let view else { return [] }
        var result = (view as? NSTextField).map { [$0.stringValue] } ?? []
        for sub in view.subviews { result += labels(in: sub) }
        return result
    }

    private static func buttons(in view: NSView?) -> [NSButton] {
        guard let view else { return [] }
        return ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap { buttons(in: $0) }
    }
}
#endif
