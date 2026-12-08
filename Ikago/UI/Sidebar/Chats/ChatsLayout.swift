import SwiftUI

/// The Chats section's geometry in the sidebar's list. The list must know a row's height before drawing it and takes
/// every drop on it (views inside a row never see drops), so the height and what is under a point come from the state and
/// the sidebar's width here, never from measuring, as the essentials' do (`SidebarEssentials`).
///
/// The full sidebar draws a header, then a row per chat, like the list's tabs. The icon sidebar draws a column: a header
/// tile, then a tile per chat.
@MainActor
enum ChatsLayout {
    /// What is under a point of the row.
    enum Spot: Equatable {
        /// The header: a click folds the section, a drag moves it.
        case header
        /// The chats: before this one (nil: after the last).
        case chats(before: String?)
        /// The space under the chats.
        case after
    }

    // MARK: Full sidebar

    static let header: CGFloat = 30
    /// A chat is a compact tab's row (`TabRowView`), the chats close together like a messages list.
    static let row: CGFloat = 30
    static let gap: CGFloat = 0
    /// On its card (`chatsOnCard`) the chats sit in from its edges, and its foot is under the last one.
    static let cardPad: CGFloat = 4
    /// The room under the last chat, before the list's next row.
    static let foot: CGFloat = 6
    /// The slim line a hidden section leaves, so it can be shown again.
    static let hiddenLine: CGFloat = 22

    /// The room above the section when it is the list's first row: the same gap under the address field as the
    /// Essentials' band leaves.
    static func lead(_ state: BrowserState) -> CGFloat { state.chatsPosition == .top ? SidebarEssentials.band : 0 }

    /// The whole row: the header and, while the section is open, a row per chat.
    static func height(_ state: BrowserState) -> CGFloat {
        let lead = lead(state)
        if state.chatsHidden { return lead + hiddenLine }
        guard !state.chatsCollapsed else { return lead + header }
        let count = CGFloat(state.chatTabs.count)
        return lead + header + count * row + max(0, count - 1) * gap + (state.chatsOnCard ? cardPad : 0) + foot
    }

    /// What is under a point of the list's row (from its top-left): over a chat's upper half is before it, its lower
    /// half before the next.
    static func spot(inRow point: CGPoint, state: BrowserState) -> Spot {
        let tabs = state.chatTabs
        let top = lead(state) + header
        guard !state.chatsHidden, !state.chatsCollapsed, point.y >= top else { return .header }
        let y = point.y - top
        let pitch = row + gap
        let index = Int(y / pitch)
        guard index < tabs.count else { return .after }
        let next = y - CGFloat(index) * pitch > row / 2 ? index + 1 : index
        return .chats(before: next < tabs.count ? tabs[next].id : nil)
    }

    // MARK: Icon sidebar

    /// The icon sidebar's tiles are 36 pt, 4 pt apart; the header is one of them.
    static let railTile: CGFloat = 36
    static let railGap: CGFloat = 4
    static let railHiddenLine: CGFloat = 16
    private static let railPad: CGFloat = 4

    static func railHeight(_ state: BrowserState) -> CGFloat {
        if state.chatsHidden { return railHiddenLine }
        guard !state.chatsCollapsed else { return railTile }
        return railTile + CGFloat(state.chatTabs.count) * (railTile + railGap) + railPad
    }

    static func railSpot(inRow point: CGPoint, state: BrowserState) -> Spot {
        let tabs = state.chatTabs
        guard !state.chatsHidden, !state.chatsCollapsed, point.y >= railTile else { return .header }
        let y = point.y - railTile
        let pitch = railTile + railGap
        let row = Int(y / pitch)
        guard row < tabs.count else { return .after }
        return .chats(before: y - CGFloat(row) * pitch > railTile / 2 ? (row + 1 < tabs.count ? tabs[row + 1].id : nil) : tabs[row].id)
    }
}
