import AppKit
import SwiftUI

/// The symbol of each command in Ikago's right-click menus. One name per action, so a command looks the same in every
/// menu it appears in (a tab's menu in the sidebar, the essentials, Top Tabs and the rail is one view,
/// `TabContextMenu`). Use these with `Label(title, systemImage: MenuSymbol.x)`; never a literal in a menu.
enum MenuSymbol {
    // Tabs
    static let duplicate = "plus.square.on.square"
    static let pin = "pin"
    static let unpin = "pin.slash"
    static let essentials = "square.grid.2x2"
    static let mute = "speaker.slash"
    static let unmute = "speaker.wave.2"
    static let sleep = "moon.zzz"
    static let watch = "eye"
    static let stopWatching = "eye.slash"
    static let close = "xmark"
    static let copyLink = "link"
    static let more = "ellipsis.circle"
    // Windows and Spaces
    static let moveToWindow = "macwindow.on.rectangle"
    static let privateWindow = "eyeglasses"
    static let moveToSpace = "arrow.right.square"
    static let moveUp = "arrow.up"
    static let moveDown = "arrow.down"
    static let newSpace = "plus.square.on.square"
    static let manageSpaces = "square.stack"
    static let notes = "note.text"
    static let collapseSpaces = "ellipsis"
    static let showSpaces = "circle.grid.3x3"
    // Split view
    static let split = "rectangle.split.2x1"
    static let removeFromSplit = "rectangle.portrait.and.arrow.right"
    static let closeSplit = "rectangle.split.2x1.slash"
    static let rotateSplit = "rectangle.split.1x2"
    // Groups
    static let newGroup = "folder.badge.plus"
    static let newTab = "plus"
    static let group = "folder"
    static let liveFolder = "dot.radiowaves.up.forward"
    static let refresh = "arrow.clockwise"
    static let removeFromGroup = "folder.badge.minus"
    static let ungroup = "rectangle.stack.badge.minus"
    static let moveOutOfGroup = "arrow.turn.up.left"
    static let rename = "pencil"
    static let appearance = "paintpalette"
    static let hide = "eye.slash"
    static let show = "eye"
    static let delete = "trash"
    // Chats
    static let chats = "bubble.left.and.bubble.right"
    // Agents
    static let agent = "sparkles"
    static let stopAgent = "stop.circle"
    // Pages and files
    static let openInTab = "arrow.up.right.square"
    static let open = "arrow.up.forward.app"
    static let showInFinder = "magnifyingglass"
    static let copy = "doc.on.doc"
    static let sort = "arrow.up.arrow.down"

    /// A group in a list of groups (Move to Group): its own symbol, or a folder when it has none or an emoji.
    static func group(_ folder: TabFolder) -> String {
        guard let icon = folder.icon, NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil else { return group }
        return icon
    }
}

/// A menu item with its symbol.
struct MenuButton: View {
    let title: String
    let symbol: String
    var role: ButtonRole?
    let action: () -> Void

    init(_ title: String, _ symbol: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) { Label(title, systemImage: symbol) }
    }
}

/// A submenu with its symbol.
struct SymbolMenu<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: Content

    var body: some View {
        Menu { content } label: { Label(title, systemImage: symbol) }
    }
}
