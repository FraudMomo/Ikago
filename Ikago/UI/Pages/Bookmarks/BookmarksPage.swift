import AppKit
import SwiftUI

// MARK: - Bookmarks page

struct BookmarksPage: View {
    let state: BrowserState
    weak var commands: BrowserCommands?
    @State private var query = ""
    @State private var folderID: String?
    /// Rows drawn so far: big folders and searches show 200 at a time instead of building thousands of rows at once.
    @State private var limit = Self.pageSize
    private static let pageSize = 200
    /// Folders and bookmarks picked for a batch action. Shift-click picks a range, ⌘-click one more; in Select mode a
    /// plain click picks too. Kept across searches so a search's results can be gathered and removed together.
    @State private var selection = BookmarkSelection()
    @State private var selecting = false
    /// The list has the keyboard: Delete, Return, Escape and ⌘A act on the selection.
    @FocusState private var listFocused: Bool
    /// Moving bookmarks and folders around the list.
    @State private var reorder = BookmarkReorder(layout: .list)

    private var folder: BookmarkFolder? { state.bookmarkFolders.first { $0.id == folderID } }
    private var matches: [Bookmark] {
        guard !query.isEmpty else { return state.bookmarks(in: folderID) }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return state.bookmarks.filter { $0.title.range(of: query, options: options) != nil || $0.url.range(of: query, options: options) != nil }
    }
    private var folders: [BookmarkFolder] {
        query.isEmpty ? state.bookmarkChildren(of: folderID)
            : state.bookmarkFolders.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        // Worked out once per update: the filters run over every bookmark.
        let matches = matches, folders = folders
        let shown = matches.prefix(limit)
        let order = folders.map { BookmarkItem.folder($0.id) } + matches.map { BookmarkItem.bookmark($0.id) }
        let inside = Dictionary(grouping: state.bookmarks, by: \.folderID).mapValues(\.count)
        let below = Dictionary(grouping: state.bookmarkFolders, by: \.parentID).mapValues(\.count)
        return PageScaffold(title: "Bookmarks", colors: state.palette, trailing: AnyView(
            TextField("Search bookmarks", text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 240)),
                            autoscroll: reorder.autoscroll) {
            VStack(alignment: .leading, spacing: 28) {
                if selecting || !selection.isEmpty {
                    selectionBar(order)
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack { navigation; Spacer(minLength: 12); toolbar(order) }
                        VStack(alignment: .leading, spacing: 12) { navigation; HStack { toolbar(order) } }
                    }
                }
                if matches.isEmpty && folders.isEmpty {
                    EmptyNote(symbol: query.isEmpty && folderID != nil ? "folder" : "bookmark", text: emptyText)
                }
                PageSection(title: query.isEmpty ? (folder?.name ?? "Bookmarks Bar") : "Search Results",
                            footer: "Shared across Spaces. Drag bookmarks and folders to reorder them, onto a folder to put them inside, or onto Back to move them up. Right-click a row, or use its ⋯ button, for more. Shift-click or ⌘-click to pick several.",
                            clips: false) {
                    ForEach(folders) { child in
                        folderRow(child, bookmarks: inside[child.id] ?? 0, folders: below[child.id] ?? 0, order: order)
                    }
                    ForEach(shown) { bookmark in
                        bookmarkRow(bookmark, order: order)
                    }
                    if matches.count > limit {
                        Button { limit += Self.pageSize } label: {
                            Text("Show \(min(Self.pageSize, matches.count - limit)) More of \(matches.count - limit)")
                                .frame(maxWidth: .infinity).padding(14).contentShape(Rectangle())
                                .chromeHover(Rectangle(), state.palette, glass: false)
                        }
                        .buttonStyle(.plain).foregroundStyle(state.palette.secondary)
                    }
                    if matches.isEmpty && folders.isEmpty { Color.clear.frame(height: 40) }
                }
                // A tab or a bookmark from the Bookmarks Bar dropped on the list goes last here.
                .bookmarkDrop(state: state, chrome: nil, folderID: folderID)
            }
            // While searching, rows come from every folder: they only go into a folder, never between rows.
            .bookmarkReorderSpace(reorder, state: state, folderID: folderID,
                                  items: folders.map { .folder($0.id) } + shown.map { .bookmark($0.id) },
                                  following: matches.dropFirst(limit).first.map { .bookmark($0.id) },
                                  parent: query.isEmpty ? folder.map { $0.parentID } : .none, reorders: query.isEmpty)
            .focusable().focused($listFocused).focusEffectDisabled()
            .onKeyPress(phases: [.down, .repeat]) { press in
                guard press.modifiers.isEmpty else { return .ignored }
                // By the character the key types: Delete and Forward Delete, Return and Enter, Escape.
                return switch press.characters {
                case "\u{7F}", "\u{F728}": removeSelection()
                case "\r", "\u{3}": openSelection()
                case "\u{1B}": endSelection()
                default: .ignored
                }
            }
            .onCommand(#selector(NSResponder.selectAll(_:))) { withAnimation(.ikagoQuick) { selection.pick(Set(order)) } }
        }
        .onChange(of: query) { _, _ in limit = Self.pageSize }
        .onChange(of: folderID) { _, _ in limit = Self.pageSize; selection.end() }
        .onChange(of: state.bookmarkFolders) { _, _ in
            if folderID != nil && folder == nil { folderID = nil }
            pruneSelection()
        }
        // Items removed elsewhere (the bar, the drawer, another window) leave the selection.
        .onChange(of: state.bookmarks) { _, _ in pruneSelection() }
    }

    private var emptyText: String {
        if !query.isEmpty { return "No matches" }
        return folderID == nil ? "Press ⌘D on a page to bookmark it, or drop a tab here"
            : "This folder is empty. Drop bookmarks here, or press ⌘D on a page"
    }

    // MARK: Rows

    private func folderRow(_ child: BookmarkFolder, bookmarks: Int, folders: Int, order: [BookmarkItem]) -> some View {
        let item = BookmarkItem.folder(child.id)
        return VStack(spacing: 0) {
            BookmarkListRow(title: child.name, detail: BookmarkListRow<EmptyView, EmptyView>.folderDetail(bookmarks: bookmarks, folders: folders),
                            palette: state.palette, picking: selecting || !selection.isEmpty, picked: selection.contains(item), opens: true,
                            action: { click(item, in: order) { withAnimation(.ikago) { folderID = child.id; query = "" } } },
                            leading: { Image(systemName: "folder").frame(width: 16).foregroundStyle(state.palette.secondary) },
                            actions: { menu(for: item) })
                .bookmarkDropInto(state: state, folderID: child.id, radius: Radius.row, color: state.palette.accent)
                .recordLayout("bookmark-row-\(child.id)")
            PageDivider()
        }
        .help(child.name)
        .contextMenu { menu(for: item) }
        .bookmarkReorder(item, in: reorder, radius: Radius.row, color: state.palette.accent, lifted: state.palette.pageBackground)
    }

    private func bookmarkRow(_ bookmark: Bookmark, order: [BookmarkItem]) -> some View {
        let item = BookmarkItem.bookmark(bookmark.id)
        return VStack(spacing: 0) {
            BookmarkListRow(title: bookmark.title, detail: bookmark.url, palette: state.palette,
                            picking: selecting || !selection.isEmpty, picked: selection.contains(item),
                            action: { click(item, in: order) { commands?.openBookmark(bookmark, forceNewTab: false) } },
                            leading: { FaviconView(pageURL: bookmark.url, iconURL: bookmark.favicon) },
                            actions: { menu(for: item) })
                .recordLayout("bookmark-row-\(bookmark.id)")
            PageDivider()
        }
        .help("\(bookmark.title)\n\(bookmark.url)")
        .contextMenu { menu(for: item) }
        .bookmarkReorder(item, in: reorder, radius: Radius.row, color: state.palette.accent, lifted: state.palette.pageBackground)
    }

    /// The menu of a row: its own, or one for all the picked rows when it is one of several.
    @ViewBuilder private func menu(for item: BookmarkItem) -> some View {
        if selection.contains(item) && selection.count > 1 {
            batchMenu
        } else if case .bookmark(let id) = item, let bookmark = state.bookmarks.first(where: { $0.id == id }) {
            BookmarkContextMenu(bookmark: bookmark, state: state, commands: commands)
        } else if case .folder(let id) = item, let folder = state.bookmarkFolders.first(where: { $0.id == id }) {
            BookmarkFolderContextMenu(folder: folder, state: state, commands: commands)
        }
    }

    // MARK: Selection

    /// A plain click opens the row (a bookmark's page, a folder) and ends the selection, or picks it while Select is on.
    private func click(_ item: BookmarkItem, in order: [BookmarkItem], open: () -> Void) {
        let flags = NSEvent.modifierFlags
        listFocused = true
        withAnimation(.ikagoQuick) {
            if flags.contains(.shift) {
                selection.extend(to: item, in: order)
            } else if flags.contains(.command) || selecting {
                selection.toggle(item)
            } else {
                selection.end(at: item)
                open()
            }
        }
    }

    private func selectButton(_ order: [BookmarkItem]) -> some View {
        Button { withAnimation(.ikagoQuick) { selecting = true; listFocused = true } } label: { Label("Select", systemImage: "checkmark.circle") }
            .disabled(order.isEmpty)
            .help("Pick bookmarks and folders to open, move or delete together. Shift-click picks a range, ⌘-click one more.")
            .recordLayout("bookmarks-select")
    }

    private func selectionBar(_ order: [BookmarkItem]) -> some View {
        let all = Set(order)
        let allPicked = !all.isEmpty && all.isSubset(of: selection.items)
        let opens = state.bookmarksToOpen(from: selection.items)
        return HStack(spacing: 10) {
            Text(selection.isEmpty ? "Click bookmarks and folders to select them" : "\(selection.count) selected")
                .font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            Spacer(minLength: 12)
            Button(allPicked ? "Deselect All" : "Select All (\(order.count))") {
                withAnimation(.ikagoQuick) { if allPicked { selection.drop(all) } else { selection.pick(all) } }
            }
            .disabled(order.isEmpty)
            .help(allPicked ? "Clear the selection" : "Pick everything shown (⌘A)")
            .recordLayout("bookmarks-select-all")
            Button("Open") { commands?.openBookmarks(opens) }
                .disabled(opens.isEmpty).help("Open the picked bookmarks, and the ones inside picked folders, in new tabs")
            Menu("Move To") { moveTargets }
                .fixedSize().disabled(selection.isEmpty).help("Move the picked bookmarks and folders into a folder")
            Button("Delete…", role: .destructive) { _ = removeSelection() }
                .disabled(selection.isEmpty).help("Delete the picked bookmarks, and folders with everything in them (Delete)")
            Button("Done") { withAnimation(.ikagoQuick) { selection.end(); selecting = false } }
                .keyboardShortcut(.cancelAction).help("Stop selecting (Esc)")
        }
        .controlSize(.small)
    }

    /// Every folder the whole selection can go into: a folder never goes into itself or one of its own.
    @ViewBuilder private var moveTargets: some View {
        Button("Bookmarks Bar") { moveSelection(to: nil) }
            .disabled(!state.canMoveBookmarkItems(selection.items, to: nil))
        ForEach(state.bookmarkFolderChoices, id: \.id) { choice in
            Button(choice.path) { moveSelection(to: choice.id) }
                .disabled(!state.canMoveBookmarkItems(selection.items, to: choice.id))
        }
    }

    /// The menu for a right-click on one of several picked rows: it acts on all of them.
    @ViewBuilder private var batchMenu: some View {
        if !state.bookmarksToOpen(from: selection.items).isEmpty {
            MenuButton("Open in New Tabs", MenuSymbol.openInTab) { commands?.openBookmarks(state.bookmarksToOpen(from: selection.items)) }
        }
        SymbolMenu(title: "Move \(selection.count) to Folder", symbol: MenuSymbol.group) { moveTargets }
        Divider()
        MenuButton("Delete \(selection.count) Items…", MenuSymbol.delete, role: .destructive) { _ = removeSelection() }
    }

    private func moveSelection(to folder: String?) {
        withAnimation(.ikago) { state.moveBookmarkItems(selection.items, to: folder) }
        selection.end()
    }

    /// Delete: asks first unless it is one bookmark or one empty folder, and ends the selection once they are gone.
    private func removeSelection() -> KeyPress.Result {
        guard !selection.isEmpty else { return .ignored }
        commands?.deleteBookmarkItems(selection.items) { selection.end(); selecting = false }
        return .handled
    }

    /// Return: a lone folder opens, a lone bookmark opens here, several open their pages in new tabs.
    private func openSelection() -> KeyPress.Result {
        guard let first = selection.items.first else { return .ignored }
        if selection.count == 1, case .folder(let id) = first {
            withAnimation(.ikago) { folderID = id; query = "" }
        } else if selection.count == 1, case .bookmark(let id) = first, let bookmark = state.bookmarks.first(where: { $0.id == id }) {
            commands?.openBookmark(bookmark, forceNewTab: false)
        } else {
            commands?.openBookmarks(state.bookmarksToOpen(from: selection.items))
        }
        return .handled
    }

    private func endSelection() -> KeyPress.Result {
        guard selecting || !selection.isEmpty else { return .ignored }
        withAnimation(.ikagoQuick) { selection.end(); selecting = false }
        return .handled
    }

    private func pruneSelection() {
        selection.keep(Set(state.bookmarks.map { BookmarkItem.bookmark($0.id) } + state.bookmarkFolders.map { BookmarkItem.folder($0.id) }))
    }

    // MARK: Toolbar

    private var navigation: some View {
        HStack(spacing: 10) {
            if let folderID {
                Button { withAnimation(.ikago) { self.folderID = folder?.parentID; query = "" } } label: {
                    Label("Back", systemImage: "chevron.left")
                }.controlSize(.small).help("Back to the folder above")
                // A row dragged onto Back, or a bookmark dropped there, moves up a level.
                .bookmarkDropInto(state: state, folderID: folder?.parentID, radius: 8, color: state.palette.accent)
                .bookmarkReorderUp(reorder, color: state.palette.accent)
                BookmarkBreadcrumb(state: state, folderID: folderID) { id in withAnimation(.ikago) { self.folderID = id; query = "" } }
            } else { Text("Organize your saved pages").font(.system(size: 13)).foregroundStyle(.secondary) }
        }
    }

    private func toolbar(_ order: [BookmarkItem]) -> some View {
        HStack(spacing: 10) {
            selectButton(order)
            Button { commands?.newBookmarkFolder(parentID: folderID) } label: { Label("New Folder", systemImage: "folder.badge.plus") }
                .help("Make a folder here")
            Menu {
                if let folder {
                    BookmarkFolderContextMenu(folder: folder, state: state, commands: commands)
                } else {
                    MenuButton("Sort by Name", MenuSymbol.sort) { withAnimation(.ikago) { state.sortBookmarkFolder(nil) } }
                }
            } label: { Image(systemName: "ellipsis") }
                .menuIndicator(.hidden).fixedSize().accessibilityLabel("More").help(folder == nil ? "Sort the Bookmarks Bar" : "Actions for this folder")
        }
    }
}
