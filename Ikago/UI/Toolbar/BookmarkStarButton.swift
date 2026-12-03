import SwiftUI

/// The star at the end of the address field: gold while the page is bookmarked, an outline under the pointer when it
/// isn't. A click bookmarks the page, or removes its bookmark.
struct BookmarkStarButton: View {
    let state: BrowserState
    let tab: TabItem
    let colors: Palette
    @State private var hovering = false

    /// The star's gold, readable on light and dark chrome.
    static let gold = Color(hex: 0xF5B400)

    static func isShown(_ state: BrowserState, tab: TabItem?, hovering: Bool) -> Bool {
        guard let tab, AddressResolver.isWebURL(tab.url) else { return false }
        return hovering || state.bookmarks.contains { $0.url == tab.url }
    }

    var body: some View {
        let saved = state.bookmarks.first { $0.url == tab.url }
        Button {
            withAnimation(.ikagoQuick) {
                if let saved { state.removeBookmark(saved.id) } else { state.addBookmark(tab) }
            }
        } label: {
            Image(systemName: saved == nil ? "star" : "star.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(saved == nil ? (hovering ? colors.text : colors.secondary) : Self.gold)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 22, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(saved == nil ? "Bookmark This Page (⌘D)" : "Remove Bookmark")
        .accessibilityLabel(saved == nil ? "Bookmark this page" : "Remove bookmark")
    }
}
