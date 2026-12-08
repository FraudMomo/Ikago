import AppKit

/// The Chats section dragged by its header (the sidebar's list moves it to another place among the sections). Its own
/// pasteboard type, read only by the list, so pages and tab targets ignore it.
enum ChatsDrag {
    static let type = NSPasteboard.PasteboardType("app.ikago.chats")
    static let marker = Data("chats".utf8)
}
