#if DEBUG
import AppKit
import Foundation

/// Notes: the old single note loads unchanged, new notes save sealed and come back, the filters (Space, site, tag, search),
/// a sticky note that reappears with its place and takes the pointer only where it is, and the quick note.
@MainActor
enum NotesChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST notes \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let directory = SessionStore.testDirectory.appending(path: "NotesChecks")
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        files(directory, check)
        filters(check)
        layout(check)
        let state = browser.state
        let saved = state.snapshot()
        defer { state.apply(saved) }
        browser.dismissCommandPalette()
        await stickyNotes(browser, base: base, check)
        await quickNote(browser, base: base, check)
        for (label, passed) in storage(state) { check(passed, label) }
        spaceDeletion(state, check)
        print("IKTEST noteschecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }

    // MARK: Files

    private static func files(_ directory: URL, _ check: (Bool, String) -> Void) {
        let file = directory.appending(path: "Notes.sealed")
        let legacy = "Buy milk\nand #eggs https://example.org"
        try? SealedStorage.seal(Data(legacy.utf8)).write(to: file)
        let before = try? Data(contentsOf: file)
        let old = NotesStore(file: file)
        check(old.loaded && old.notes.count == 1 && old.notes[0].text == legacy && old.notes[0].space == nil && old.notes[0].sticky == nil,
              "the single note of older versions loads unchanged, as one note")
        check((try? Data(contentsOf: file)) == before, "reading the older notes file leaves it as it was")
        let plain = directory.appending(path: "Plain.sealed")
        try? Data(legacy.utf8).write(to: plain)
        check(NotesStore(file: plain).notes.first?.text == legacy, "a notes file from before encryption loads too")

        let marker = "Sealed marker " + UUID().uuidString
        let space = UUID().uuidString
        let placement = StickyPlacement(wholeSite: false, x: 0.25, y: 0.5, collapsed: true)
        old.add(Note(text: marker, color: "pink", space: space, url: "https://example.org/a", title: "Example", sticky: placement))
        old.saveNow()
        let raw = (try? Data(contentsOf: file)) ?? Data()
        check(SealedStorage.isSealed(raw) && raw.range(of: Data(marker.utf8)) == nil && raw.range(of: Data(legacy.utf8)) == nil,
              "new notes are saved sealed, with no text readable on disk")
        let restored = NotesStore(file: file)
        let note = restored.notes.first { $0.text == marker }
        check(restored.notes.count == 2 && restored.notes.contains { $0.text == legacy } && restored.notes.first?.text == marker,
              "the older note and the new one come back, newest first")
        check(note?.color == "pink" && note?.space == space && note?.url == "https://example.org/a" && note?.title == "Example"
              && note?.sticky == placement && (note?.created ?? 0) > 0, "a note's color, Space, page and sticky place come back")

        // A hand-made file: fields left out, numbers out of range, a repeated id.
        let odd = #"{"notes":[{"created":1,"id":"a","modified":1,"sticky":{"collapsed":false,"wholeSite":true,"x":7.5,"y":-3},"text":"x"},{"created":1,"id":"a","modified":1,"text":"again"},{"id":"b","text":"y"}],"version":2}"#
        let decoded = try? NoteFile.decode(Data(odd.utf8))
        check(decoded?.count == 2 && decoded?[0].sticky?.x == 1 && decoded?[0].sticky?.y == 0 && decoded?[1].created == 0,
              "numbers outside the page are clamped, a repeated id dropped, fields left out are fine")
        let damaged = #"{"notes":[{"created":1e999,"id":"a","text":"x"}],"version":2}"#
        let hurt = directory.appending(path: "Damaged.sealed")
        try? SealedStorage.seal(Data(damaged.utf8)).write(to: hurt)
        let refused = NotesStore(file: hurt)
        check(!refused.loaded && refused.error != nil && refused.notes.isEmpty, "a damaged notes file is refused, never shown as a note")
        check((try? NoteFile.decode(Data([0xFF, 0xFE, 0x00, 0x80]))) == nil, "a file that is neither format is refused, not read as notes")
    }

    /// The encryption and private-window checks of the shared store (the profile's own, in test mode a disposable file).
    static func storage(_ state: BrowserState) -> [String: Bool] {
        guard WebProfiles.isTestMode else { return ["notes checks use disposable storage": false] }
        let store = NotesStore.store(for: state)
        let marker = "Notes encryption fixture " + UUID().uuidString
        let added = store.add(Note(text: marker))
        store.saveNow()
        let sealed = try? Data(contentsOf: NotesStore.defaultFile)
        let clear = sealed.flatMap { try? SealedStorage.open($0) }
        var results = ["notes persist encrypted": clear.flatMap { try? NoteFile.decode($0) }?.contains { $0.text == marker } == true
            && sealed?.range(of: Data(marker.utf8)) == nil]
        store.remove(added.id)
        store.saveNow()
        let privateState = BrowserState(privateFrom: state)
        let privateStore = NotesStore.store(for: privateState)
        privateStore.add(Note(text: "private-only-note"))
        privateStore.saveNow()
        NotesStore.flush()
        let onDisk = try? Data(contentsOf: NotesStore.defaultFile)
        results["private notes never reach the disk"] = onDisk.flatMap { try? SealedStorage.open($0) }.flatMap { try? NoteFile.decode($0) }?
            .contains { $0.text == "private-only-note" } != true
        NotesStore.closePrivate(privateState.privateProfileID)
        results["private notes are cleared on close"] = !NotesStore.isOpen(privateState.privateProfileID)
        return results
    }

    // MARK: Filters

    private static func filters(_ check: (Bool, String) -> Void) {
        let work = UUID(), home = UUID()
        func note(_ id: String, _ text: String, space: UUID?, url: String? = nil, title: String? = nil, modified: Double) -> Note {
            Note(id: id, text: text, created: modified, modified: modified, space: space?.uuidString, url: url, title: title)
        }
        let notes = [
            note("1", "Alpha plan #work #Plan", space: work, url: "https://a.example/x", title: "A page", modified: 4),
            note("2", "beta groceries #home", space: home, modified: 3),
            note("3", "gamma #work again", space: nil, modified: 2),
            note("4", "delta", space: work, url: "https://b.example:8443/p", title: "Docs", modified: 1),
        ]
        func ids(_ filter: NoteFilter) -> String { filter.apply(to: notes).map(\.id).joined() }
        check(ids(NoteFilter()) == "1234", "every note shows when nothing is filtered, newest first")
        check(ids(NoteFilter(space: work)) == "134" && ids(NoteFilter(space: home)) == "23",
              "a Space shows its own notes and the notes of every Space, not another Space's")
        check(ids(NoteFilter(query: "ALPHA")) == "1" && ids(NoteFilter(query: "docs")) == "4" && ids(NoteFilter(query: "b.example")) == "4",
              "search finds text, page titles and addresses, whatever the case")
        check(ids(NoteFilter(query: "work again")) == "3" && ids(NoteFilter(query: "work zzz")) == "", "every word of a search must match")
        check(ids(NoteFilter(query: "#work")) == "13" && ids(NoteFilter(tag: "work")) == "13" && ids(NoteFilter(tag: "plan")) == "1",
              "a #tag finds the notes that have it, whatever its case")
        check(ids(NoteFilter(space: work, site: "https://b.example:8443")) == "4" && ids(NoteFilter(site: "https://a.example", tag: "home")) == "",
              "site and tag filters combine with the Space")
        check(NoteFilter.sites(in: notes) == ["https://a.example", "https://b.example:8443"], "the sites are those of the pages notes were written on")
        check(NoteFilter.tags(in: notes) == ["work", "home", "plan"], "tags come most used first")
        check(Note(text: "a #One #one #two. x#no # #-").tags == ["one", "two", "-"], "tags are words that start with #, once each")
        let page = "https://Example.com:8080/a?b=1#c"
        check(Note.origin(of: page) == "https://example.com:8080" && Note.page(of: page) == "https://Example.com:8080/a?b=1"
              && Note.origin(of: "ikago://notes") == nil && Note.origin(of: "about:blank") == nil, "a site is its origin, a page its address without the fragment")
        let site = Note(url: "https://example.com/a", sticky: StickyPlacement())
        let exact = Note(url: "https://example.com/a", sticky: StickyPlacement(wholeSite: false))
        check(site.isStuck(to: "https://example.com/other#x") && !site.isStuck(to: "https://example.org/a") && !site.isStuck(to: "http://example.com/a")
              && exact.isStuck(to: "https://example.com/a#top") && !exact.isStuck(to: "https://example.com/other") && !Note(url: "https://example.com/a").isStuck(to: "https://example.com/a"),
              "a note is stuck to its whole site or to its exact page, and only when it is stuck")
    }

    // MARK: Placing

    private static func layout(_ check: (Bool, String) -> Void) {
        let area = CGSize(width: 800, height: 600)
        let placement = StickyPlacement(wholeSite: true, x: 0.3, y: 0.4, collapsed: false)
        let origin = StickyLayout.origin(of: placement, in: area)
        let size = StickyLayout.size(collapsed: false, in: area)
        check(abs(origin.x - 0.3 * (800 - size.width)) < 0.01 && abs(origin.y - 0.4 * (600 - size.height)) < 0.01, "a note's place is a fraction of the room the page leaves it")
        let again = StickyLayout.placement(dragging: placement, to: origin, in: area)
        check(abs(again.x - 0.3) < 0.0001 && abs(again.y - 0.4) < 0.0001, "a place survives being turned into points and back")
        check(StickyLayout.placement(dragging: placement, to: CGPoint(x: -500, y: 5000), in: area).x == 0
              && StickyLayout.placement(dragging: placement, to: CGPoint(x: -500, y: 5000), in: area).y == 1, "dragging out of the page area stops at its edge")
        let bigger = CGSize(width: 1600, height: 1000)
        let moved = StickyLayout.origin(of: placement, in: bigger)
        check(moved.x > origin.x && moved.y > origin.y && moved.x + size.width <= bigger.width, "a larger window keeps the note in the same relative place")
        let tiny = CGSize(width: 10, height: 10)
        let corner = StickyLayout.origin(of: StickyPlacement(x: 1, y: 1), in: tiny)
        check(corner.x.isFinite && corner.y.isFinite && StickyLayout.placement(dragging: placement, to: .zero, in: tiny).x.isFinite, "a page area with no room for a note never gives odd numbers")
        let tab = StickyLayout.origin(of: StickyPlacement(x: 0.9, y: 0.5, collapsed: true), in: area)
        check(tab.x == 800 - StickyLayout.tab.width && StickyLayout.origin(of: StickyPlacement(x: 0.1, y: 0.5, collapsed: true), in: area).x == 0,
              "a collapsed note is a tab on the nearer edge")
    }

    // MARK: Over the page

    private static func stickyNotes(_ browser: BrowserWindowController, base: String, _ check: (Bool, String) -> Void) async {
        let state = browser.state
        func settle(_ ms: Int = 700) async { try? await Task.sleep(for: .milliseconds(ms)) }
        guard let window = browser.window, let root = window.contentView, let frameView = root.superview,
              let host = root.firstDescendant(of: ContentContainerView.self), let content = host.subviews.first?.subviews.first else {
            return check(false, "the page's host is in the window")
        }
        let store = NotesStore.store(for: state)
        let start = store.notes.map(\.id)
        defer { for note in store.notes where !start.contains(note.id) { store.remove(note.id) } }
        guard let tab = state.newTab(url: base + "/") else { return check(false, "a page opens for the sticky note") }
        await settle(2500)
        browser.stickNoteOnSite(nil)
        await settle()
        guard let note = store.stickies(on: tab.url).first else { return check(false, "Stick Note on This Site sticks a note on the page") }
        check(note.url == Note.page(of: tab.url) && note.space == state.activeSpaceID.uuidString && note.title == tab.displayTitle
              && note.sticky?.wholeSite == true && browser.chrome.focusStickyID != note.id, "the new note knows its page, title and Space, and takes the keyboard")
        check(window.firstResponder is NSTextView && (window.firstResponder as? NSView)?.isDescendant(of: content) == false,
              "the new sticky note's text has the keyboard, not the page")

        // Where a point of the page area (from its top left) lands: on the page, or on something over it.
        func onPage(_ point: CGPoint) -> Bool {
            let area = host.convert(host.bounds, to: nil)
            let hit = root.hitTest(frameView.convert(NSPoint(x: area.minX + point.x, y: area.maxY - point.y), from: nil))
            return hit?.isDescendant(of: content) == true
        }
        func rect(_ placement: StickyPlacement) -> CGRect {
            let area = host.bounds.size
            return CGRect(origin: StickyLayout.origin(of: placement, in: area), size: StickyLayout.size(collapsed: placement.collapsed, in: area))
        }
        func takesPointer(_ placement: StickyPlacement, _ label: String) {
            let r = rect(placement)
            let inside = !onPage(CGPoint(x: r.midX, y: r.midY)) && !onPage(CGPoint(x: r.minX + 6, y: r.minY + 6)) && !onPage(CGPoint(x: r.maxX - 6, y: r.maxY - 6))
            let beside = [CGPoint(x: r.minX - 8, y: r.midY), CGPoint(x: r.maxX + 8, y: r.midY), CGPoint(x: r.midX, y: r.minY - 8), CGPoint(x: r.midX, y: r.maxY + 8)]
                .filter { $0.x > 1 && $0.y > 1 && $0.x < host.bounds.width - 1 && $0.y < host.bounds.height - 1 }
            check(inside, "\(label): the note takes the pointer on its own shape")
            check(!beside.isEmpty && beside.allSatisfy(onPage), "\(label): beside the note the pointer reaches the page")
        }
        func place(_ change: (inout StickyPlacement) -> Void) async {
            store.update(note.id, edit: false) { if var sticky = $0.sticky { change(&sticky); $0.sticky = sticky } }
            await settle(500)
        }
        let first = StickyPlacement(wholeSite: false, x: 0.3, y: 0.4)
        await place { $0 = first }
        takesPointer(first, "on its page")
        browser.chrome.focusStickyID = nil
        window.makeFirstResponder(nil)

        // Away to another page of the site, and back.
        browser.open(base + "/find.html", inNewTab: false)
        await settle(2500)
        let there = rect(first)
        check(store.stickies(on: state.activeTab?.url ?? "").isEmpty && onPage(CGPoint(x: there.midX, y: there.midY)),
              "a note stuck to one page is not over the site's other pages")
        browser.open(base + "/", inNewTab: false)
        await settle(2500)
        check(store.stickies(on: state.activeTab?.url ?? "").count == 1 && store.note(note.id)?.sticky == first, "back on its page the note is there, in the same place")
        takesPointer(first, "back on its page")

        // The whole site.
        await place { $0.wholeSite = true }
        browser.open(base + "/find.html", inNewTab: false)
        await settle(2500)
        check(store.stickies(on: state.activeTab?.url ?? "").count == 1, "a note stuck to the whole site shows on its other pages")
        takesPointer(first, "on another page of the site")

        // Collapsed to a tab at the edge.
        var collapsed = first
        collapsed.wholeSite = true
        collapsed.collapsed = true
        await place { $0.collapsed = true }
        takesPointer(collapsed, "collapsed")
        let tabRect = rect(collapsed)
        check(tabRect.minX == 0 && tabRect.width < 40, "a collapsed note is a small tab at the page's edge")
        await place { $0.collapsed = false }
        takesPointer(first.with(wholeSite: true), "expanded again")
        store.remove(note.id)
        await settle(400)
        check(onPage(CGPoint(x: there.midX, y: there.midY)), "a deleted note leaves the page free")
        state.closeTab(tab.id)
    }

    // MARK: Deleting a Space

    private static func spaceDeletion(_ state: BrowserState, _ check: (Bool, String) -> Void) {
        let store = NotesStore.store(for: state), home = state.activeSpaceID
        let space = state.createSpace(name: "Notes Space", symbol: "star", isolated: false)
        let note = store.add(Note(text: "Kept when its Space goes", space: space.id.uuidString))
        defer { store.remove(note.id) }
        state.switchSpace(space.id)
        state.deleteSpace(space.id)
        check(store.note(note.id)?.space == state.activeSpaceID.uuidString && state.activeSpaceID == home,
              "deleting a Space moves its notes to the Space you land on")
    }

    // MARK: Quick note

    private static func quickNote(_ browser: BrowserWindowController, base: String, _ check: (Bool, String) -> Void) async {
        let state = browser.state
        func settle(_ ms: Int = 600) async { try? await Task.sleep(for: .milliseconds(ms)) }
        guard let window = browser.window, let content = window.contentView?.firstDescendant(of: ContentContainerView.self)?.subviews.first else {
            return check(false, "the page's host is in the window")
        }
        let store = NotesStore.store(for: state)
        let start = store.notes.map(\.id)
        defer { for note in store.notes where !start.contains(note.id) { store.remove(note.id) } }
        guard let tab = state.newTab(url: base + "/find.html") else { return check(false, "a page opens for the quick note") }
        await settle(2500)
        browser.showQuickNote(nil)
        await settle()
        guard let session = browser.chrome.quickNote else { return check(false, "the quick note opens") }
        check(window.firstResponder is NSTextView && (window.firstResponder as? NSView)?.isDescendant(of: content) == false, "the quick note's text has the keyboard")
        check(store.note(session.id) == nil, "nothing is saved until something is written")
        (window.firstResponder as? NSTextView)?.insertText("Remember this #idea", replacementRange: NSRange(location: 0, length: 0))
        await settle()
        let note = store.note(session.id)
        check(note?.text == "Remember this #idea" && note?.url == tab.url && note?.title == tab.displayTitle && note?.space == state.activeSpaceID.uuidString
              && note?.sticky == nil, "the quick note saves into Notes with the page's link and title and the Space")
        store.saveNow()
        let reopened = NotesStore(file: NotesStore.defaultFile)
        check(reopened.notes.contains { $0.id == session.id && $0.text == "Remember this #idea" && $0.url == tab.url }, "the quick note is on disk, sealed, with its link")
        escape(in: window)
        await settle()
        check(browser.chrome.quickNote == nil && store.note(session.id) != nil, "Esc closes the quick note and keeps what was written")
        check(!(window.firstResponder is NSTextView) || (window.firstResponder as? NSView)?.isDescendant(of: content) == true, "the page has the keyboard again")

        browser.showQuickNote(nil)
        await settle()
        let count = store.notes.count
        escape(in: window)
        await settle()
        check(browser.chrome.quickNote == nil && store.notes.count == count, "a quick note left empty is not kept")
        let other = state.createSpace(name: "Notes check Space", symbol: "star", isolated: false)
        browser.showQuickNote(nil)
        await settle()
        check(browser.chrome.quickNote?.space == other.id.uuidString, "a quick note written in another Space belongs to that Space")
        browser.closeQuickNote()
        state.deleteSpace(other.id)
        state.closeTab(tab.id)
    }

    private static func escape(in window: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                            isARepeat: false, keyCode: 53) {
                window.sendEvent(event)
            }
        }
    }

    // MARK: Demo

    /// The quick note open on the page in front with `text` written in it, for screenshots.
    static func quickDemo(_ browser: BrowserWindowController, text: String) async {
        browser.showQuickNote(nil)
        try? await Task.sleep(for: .milliseconds(500))
        (browser.window?.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: 0, length: 0))
        try? await Task.sleep(for: .milliseconds(400))
    }

    /// Notes for screenshots: a board of notes in two Spaces, and two stuck on the page in front.
    static func seed(_ browser: BrowserWindowController) {
        let state = browser.state
        let store = NotesStore.store(for: state)
        let work = state.spaces.dropFirst().first?.id.uuidString
        let me = state.activeSpaceID.uuidString
        let samples: [(String, NoteColor, String?, String?, String?)] = [
            ("Ideas for the launch post\n#writing #launch\nhttps://example.org/draft", .yellow, me, nil, nil),
            ("Ask about the invoice before Friday #work", .pink, work ?? me, "https://billing.example.com/invoices", "Invoices"),
            ("Pasta night: lemon, garlic, parsley, chili flakes. Don’t forget the bread #home", .green, me, nil, nil),
            ("Look at the new text API in the docs\n#reading", .blue, me, "https://developer.example.com/docs/text", "Text API"),
            ("Call the dentist", .lavender, me, nil, nil),
            ("Read later: the history of the post-it note #reading #home", .yellow, work ?? me, "https://example.org/post-it", "A short history of the post-it"),
        ]
        for (index, sample) in samples.enumerated() {
            var note = Note(text: sample.0, color: sample.1.rawValue, space: sample.2, url: sample.3, title: sample.4)
            note.created = Date.now.timeIntervalSince1970 - Double(index) * 3600
            note.modified = note.created
            store.add(note)
            store.update(note.id, edit: false) { $0.created = note.created; $0.modified = note.modified }
        }
        guard let tab = state.activeTab, let address = Note.page(of: tab.url) else { return }
        store.add(Note(text: "Check the pricing before Friday #work\nhttps://example.org/pricing", color: "yellow", space: me, url: address, title: tab.displayTitle,
                       sticky: StickyPlacement(x: 0.72, y: 0.12)))
        store.add(Note(text: "Ask about shipping", color: "blue", space: me, url: address, title: tab.displayTitle,
                       sticky: StickyPlacement(x: 0.9, y: 0.55, collapsed: true)))
    }
}

private extension StickyPlacement {
    func with(wholeSite: Bool) -> StickyPlacement {
        var copy = self
        copy.wholeSite = wholeSite
        return copy
    }
}
#endif
