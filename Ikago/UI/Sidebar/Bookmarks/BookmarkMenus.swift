import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Bookmark menus
struct BookmarkContextMenu: View {
    let bookmark: Bookmark
    let state: BrowserState
    weak var commands: BrowserCommands?

    var body: some View {
        MenuButton("Open in New Tab", MenuSymbol.openInTab) { commands?.openBookmark(bookmark, forceNewTab: true) }
        MenuButton("Open in Private Window", MenuSymbol.privateWindow) { commands?.openInPrivateWindow(bookmark.url) }
        Divider()
        SymbolMenu(title: "Move to Folder", symbol: MenuSymbol.group) {
            Button("Bookmarks Bar") { state.moveBookmark(bookmark.id, to: nil) }
            ForEach(state.bookmarkFolderChoices, id: \.id) { choice in
                Button(choice.path) { state.moveBookmark(bookmark.id, to: choice.id) }
            }
        }
        MenuButton("Edit…", MenuSymbol.rename) { commands?.editBookmark(bookmark) }
        Divider()
        MenuButton("Copy Link", MenuSymbol.copyLink) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(bookmark.url, forType: .string)
        }
        Divider()
        MenuButton("Remove Bookmark", MenuSymbol.delete, role: .destructive) { withAnimation(.ikago) { state.removeBookmark(bookmark.id) } }
    }
}

/// A folder's menu, the same on the Bookmarks Bar, in the drawer and on the Bookmarks page.
struct BookmarkFolderContextMenu: View {
    let folder: BookmarkFolder
    let state: BrowserState
    weak var commands: BrowserCommands?

    var body: some View {
        let item = BookmarkItem.folder(folder.id)
        let reach = state.bookmarkReach(of: [item])
        let pages = state.bookmarksToOpen(from: [item])
        if !pages.isEmpty {
            MenuButton("Open All in Tabs", MenuSymbol.openInTab) { commands?.openBookmarks(pages) }
            Divider()
        }
        MenuButton("New Folder Inside…", MenuSymbol.newGroup) { commands?.newBookmarkFolder(parentID: folder.id) }
        MenuButton("Rename Folder…", MenuSymbol.rename) { commands?.renameBookmarkFolder(folder.id) }
        SymbolMenu(title: "Move to Folder", symbol: MenuSymbol.group) {
            Button("Bookmarks Bar") { withAnimation(.ikago) { state.moveBookmarkItems([item], to: nil) } }
                .disabled(!state.canMoveBookmarkItems([item], to: nil))
            ForEach(state.bookmarkFolderChoices, id: \.id) { choice in
                Button(choice.path) { withAnimation(.ikago) { state.moveBookmarkItems([item], to: choice.id) } }
                    .disabled(!state.canMoveBookmarkItems([item], to: choice.id))
            }
        }
        if !reach.isSingle {
            MenuButton("Sort by Name", MenuSymbol.sort) { withAnimation(.ikago) { state.sortBookmarkFolder(folder.id) } }
            Divider()
            MenuButton("Remove Folder, Keep Bookmarks", MenuSymbol.removeFromGroup) {
                withAnimation(.ikago) { state.removeBookmarkFolder(folder.id) }
            }
            MenuButton("Delete Folder and Contents…", MenuSymbol.delete, role: .destructive) {
                commands?.deleteBookmarkItems([item], then: nil)
            }
        } else {
            Divider()
            MenuButton("Delete Folder", MenuSymbol.delete, role: .destructive) { commands?.deleteBookmarkItems([item], then: nil) }
        }
    }
}

/// Native nested menus keep long folder hierarchies off the bar itself.
struct BookmarkFolderMenu: View {
    let folder: BookmarkFolder
    let state: BrowserState
    weak var commands: BrowserCommands?
    var colors: Palette? = nil

    var body: some View {
        let palette = colors ?? state.palette
        Menu {
            ForEach(state.bookmarkChildren(of: folder.id)) { child in
                BookmarkFolderMenu(folder: child, state: state, commands: commands, colors: palette)
            }
            ForEach(state.bookmarks(in: folder.id)) { bookmark in
                Button { commands?.openBookmark(bookmark, forceNewTab: false) } label: { Text(bookmark.title) }
            }
            if state.bookmarkChildren(of: folder.id).isEmpty && state.bookmarks(in: folder.id).isEmpty { Text("Empty Folder") }
            Divider()
            Button("New Folder…") { commands?.newBookmarkFolder(parentID: folder.id) }
            Button("Manage Bookmarks…") { commands?.openPage(.bookmarks) }
        } label: {
            Label(folder.name, systemImage: "folder")
                .lineLimit(1).frame(maxWidth: 150)
        }
        .menuStyle(.borderlessButton).fixedSize()
        .foregroundStyle(palette.text).tint(palette.text)
        .contextMenu { BookmarkFolderContextMenu(folder: folder, state: state, commands: commands) }
    }
}

// MARK: - Bookmark drop
/// A bookmark dragged out of the Bookmarks Bar or the sidebar's bookmarks. Home and the Bookmarks page move their own
/// items in place (`BookmarkReorder`) and take these, and tabs, as drops.
struct BookmarkDrag: Codable, Transferable {
    let id: String
    static var transferRepresentation: some TransferRepresentation { CodableRepresentation(contentType: .ikagoBookmark) }
}

// Declared in Info.plist (UTExportedTypeDeclarations): an undeclared type matches no drop target.
extension UTType {
    static let ikagoBookmark = UTType(exportedAs: "app.ikago.bookmark")
}

/// Where a drop puts what is dragged: into `folderID` (nil: the Bookmarks Bar), just before the bookmark `before`, else
/// last. Saving an open tab here keeps the tab alive.
struct BookmarkPlacement {
    var folderID: String?
    var before: String? = nil

    static let types: [UTType] = [.ikagoBookmark, .ikagoTab]

    func perform(_ providers: [NSItemProvider], state: BrowserState, chrome: ChromeModel?) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.ikagoTab.identifier) {
            TabDrag.load(provider, into: nil) { id in
                chrome?.endTabDrag()
                guard let tab = state.tab(id), AddressResolver.isWebURL(tab.url) else { return }
                state.addBookmark(tab)
                if let bookmark = state.bookmarks.first(where: { $0.url == tab.url }) {
                    withAnimation(.ikago) { state.placeBookmark(bookmark.id, in: folderID, before: before) }
                }
            }
            return true
        }
        provider.loadDataRepresentation(forTypeIdentifier: UTType.ikagoBookmark.identifier) { data, _ in
            guard let data, let drag = try? JSONDecoder().decode(BookmarkDrag.self, from: data) else { return }
            Task { @MainActor in withAnimation(.ikago) { state.placeBookmark(drag.id, in: folderID, before: before) } }
        }
        return true
    }
}

extension View {
    /// A drop anywhere on a list or a grid of bookmarks: last in `folderID` (nil: the Bookmarks Bar).
    func bookmarkDrop(state: BrowserState, chrome: ChromeModel?, folderID: String?) -> some View {
        onDrop(of: BookmarkPlacement.types, isTargeted: nil) { providers in
            BookmarkPlacement(folderID: folderID).perform(providers, state: state, chrome: chrome)
        }
    }

    /// A drop that puts what is dragged into `folderID` (a folder, a Back button), lit while the drag is over it.
    func bookmarkDropInto(state: BrowserState, folderID: String?, radius: CGFloat = Radius.card, color: Color) -> some View {
        modifier(BookmarkDropInto(state: state, folderID: folderID, radius: radius, color: color))
    }
}

private struct BookmarkDropInto: ViewModifier {
    let state: BrowserState
    let folderID: String?
    let radius: CGFloat
    let color: Color
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .onDrop(of: BookmarkPlacement.types, isTargeted: $targeted) { providers in
                BookmarkPlacement(folderID: folderID).perform(providers, state: state, chrome: nil)
            }
            .overlay { if targeted { BookmarkDropHighlight(radius: radius, color: color).transition(.opacity) } }
            .animation(.ikagoQuick, value: targeted)
    }
}

// MARK: - Bookmark shortcut
struct BookmarkShortcut: View {
    let bookmark: Bookmark
    let state: BrowserState
    let colors: Palette
    weak var commands: BrowserCommands?
    var sidebar = false
    @State private var hovering = false

    var body: some View {
        Button { commands?.openBookmark(bookmark, forceNewTab: false) } label: {
            HStack(spacing: 7) {
                FaviconView(pageURL: bookmark.url, iconURL: bookmark.favicon, size: 13)
                Text(bookmark.title).font(.system(size: 12)).lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: sidebar ? .infinity : 160, alignment: .leading)
            .frame(height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(colors.text.opacity(0.85))
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(hovering ? colors.hover : .clear))
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .contextMenu { BookmarkContextMenu(bookmark: bookmark, state: state, commands: commands) }
        .draggable(BookmarkDrag(id: bookmark.id))
        .onMiddleClick { commands?.openBookmark(bookmark, forceNewTab: true) }
        .help("\(bookmark.title)\n\(bookmark.url)")
    }
}
