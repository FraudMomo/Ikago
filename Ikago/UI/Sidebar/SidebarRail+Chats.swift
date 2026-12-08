import SwiftUI

/// The Chats section in the icon sidebar: one row of the rail's list, a column of tiles under a header tile with the chat glyph (a click folds the section, a drag moves it; the list takes both). The
/// chats are Essentials-style tiles of their own: their clicks, menus and drags are the tiles'. Hidden, a slim line is left
/// that shows it again; folded, the header carries the chats' news.
extension SidebarRail {
    @ViewBuilder func chatsCell(colors: Palette) -> some View {
        let width = (namedWidth ?? BrowserState.sidebarRailWidth) - 2 * Self.tileInset
        if state.chatsHidden {
            hiddenChats(colors, width: width)
        } else {
            let open = !state.chatsCollapsed
            VStack(alignment: .leading, spacing: ChatsLayout.railGap) {
                chatsHeader(colors, open: open)
                if open {
                    ForEach(state.chatTabs) { tab in tabTile(tab, colors: colors, essential: true) }
                }
            }
            .padding(.bottom, open ? 4 : 0)
            .frame(width: width, alignment: .leading)
            .contextMenu { ChatsSectionMenu(state: state) }
            .recordLayout("rail-chats", enabled: !isCopy)
        }
    }

    private func chatsHeader(_ colors: Palette, open: Bool) -> some View {
        let news = state.chatsAttention
        let count = state.chatTabs.count
        let containsActive = state.chatTabs.contains { $0.id == state.activeTabID }
        return railIcon("Chats", colors: colors, weight: .semibold, detail: open ? nil : "\(count)") {
            ChatsGlyph(size: 24)
                .overlay(alignment: .topTrailing) {
                    if !open && news != .none {
                        AttentionBadge(attention: news).recordLayout("attention-chats-header", enabled: !isCopy).offset(x: 7, y: -6)
                    }
                }
                .frame(width: 36, height: 36)
        }
        .frame(height: ChatsLayout.railTile)
        .background {
            TabSelectionHighlight(shape: RoundedRectangle(cornerRadius: Radius.row, style: .continuous),
                                  active: containsActive && !open && !magnified, colors: colors)
        }
        .contentShape(RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        .modifier(RailTileHover(colors: colors, quiet: quietHover, named: namedWidth != nil))
        .help(quietHover ? "" : (open ? "Collapse Chats" : "Expand Chats"))
        .recordLayout("rail-chats-header", enabled: !isCopy)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Chats")
        .accessibilityValue((open ? "expanded, " : "collapsed, ") + (count == 1 ? "1 chat" : "\(count) chats")
                            + (news.spokenLabel.map { ", \($0)" } ?? ""))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { withAnimation(.ikago) { state.setChatsCollapsed(open) } }
    }

    private func hiddenChats(_ colors: Palette, width: CGFloat) -> some View {
        HStack(spacing: 4) {
            Capsule().fill(colors.separator).frame(height: 1)
            Image(systemName: MenuSymbol.chats).font(.system(size: 9, weight: .semibold)).foregroundStyle(colors.tertiary)
            Capsule().fill(colors.separator).frame(height: 1)
        }
        .padding(.horizontal, 6)
        .frame(width: width, height: ChatsLayout.railHiddenLine)
        .contentShape(Rectangle())
        .help("Show Chats")
        .contextMenu { ChatsSectionMenu(state: state) }
        .recordLayout("show-hidden-chats", enabled: !isCopy)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chats hidden")
        .accessibilityHint("Shows the Chats section")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { withAnimation(.ikago) { state.setChatsHidden(false) } }
    }
}
