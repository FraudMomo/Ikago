import SwiftUI

/// The Chats section as one row of the sidebar's list (`SidebarOutline.Row.Kind.chats`): a quiet header ("Chats", a fold
/// chevron, while folded the chats' news added up, and New Chat at its end), then a row per chat like the list's tabs,
/// with the time each was last used. The list takes the header's click (fold) and drag (move the section) and every drop
/// on the row (`ChatsLayout.spot`); the rows and New Chat are the row's own controls. Hidden, only a slim line is left,
/// which shows the section again.
struct SidebarChats: View {
    let state: BrowserState
    let chrome: ChromeModel
    weak var commands: BrowserCommands?
    var onSelection: (() -> Void)? = nil
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = state.palette
        Group {
            if state.chatsHidden {
                hiddenLine(colors)
            } else {
                section(colors)
            }
        }
        .padding(.top, ChatsLayout.lead(state))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contextMenu { ChatsSectionMenu(state: state) }
        .animation(reduceMotion ? nil : .ikagoQuick, value: state.chatsHidden)
    }

    private func section(_ colors: Palette) -> some View {
        let open = !state.chatsCollapsed
        let tabs = state.chatTabs
        let card = state.chatsOnCard
        let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
        return VStack(spacing: 0) {
            header(colors, open: open, count: tabs.count)
                .frame(height: ChatsLayout.header)
            if open {
                VStack(spacing: ChatsLayout.gap) {
                    ForEach(tabs) { tab in
                        ChatRow(tab: tab, state: state, chrome: chrome, colors: colors, commands: commands, onSelection: onSelection)
                            .frame(height: ChatsLayout.row)
                    }
                }
                .padding(.horizontal, card ? ChatsLayout.cardPad : 0)
                .padding(.bottom, card ? ChatsLayout.cardPad : 0)
                .transition(.opacity)
            }
        }
        // One soft surface for the header and the chats, like a group's card.
        .background { if card { shape.fill(colors.text.opacity(colors.isDark ? 0.06 : 0.05)) } }
        .animation(reduceMotion ? nil : .ikagoQuick, value: card)
        .animation(reduceMotion ? nil : .ikagoQuick, value: tabs.map(\.id))
        .animation(reduceMotion ? nil : .ikagoQuick, value: open)
        .recordLayout("sidebar-chats")
    }

    private func header(_ colors: Palette, open: Bool, count: Int) -> some View {
        let news = state.chatsAttention
        return HStack(spacing: 6) {
            Image(systemName: "message.fill").font(.system(size: 11, weight: .medium)).foregroundStyle(colors.secondary)
                .accessibilityHidden(true)
            Text("Chats").font(.system(size: 12, weight: .medium)).foregroundStyle(hovering ? colors.text : colors.secondary)
            Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold)).padding(.leading, -2)
                .rotationEffect(.degrees(open ? 0 : -90))
                .foregroundStyle(colors.tertiary)
            if !open && news != .none {
                AttentionBadge(attention: news).recordLayout("attention-chats-header").padding(.leading, 4).transition(.opacity)
            }
            Spacer(minLength: 4)
            NewChatButton(state: state, colors: colors)
        }
        .padding(.leading, 10)
        .padding(.trailing, 2)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .sidebarHover($hovering)
        .animation(.ikagoQuick, value: hovering)
        .help(open ? "Collapse Chats" : "Expand Chats")
        .recordLayout("sidebar-chats-header")
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chats")
        .accessibilityValue((open ? "expanded, " : "collapsed, ") + (count == 1 ? "1 chat" : "\(count) chats")
                            + (news.spokenLabel.map { ", \($0)" } ?? ""))
        .accessibilityAction(named: open ? "Collapse" : "Expand") { withAnimation(.ikago) { state.setChatsCollapsed(open) } }
    }

    /// New Chat: a menu of the chat sites, each a new chat in front and in the section.
    private struct NewChatButton: View {
        let state: BrowserState
        let colors: Palette
        @State private var hovering = false

        var body: some View {
            Menu {
                ForEach(ChatSites.starts, id: \.url) { site in
                    Button(site.name) { withAnimation(.ikago) { state.newChat(at: site.url) } }
                }
            } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(hovering ? colors.text : colors.secondary)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(hovering ? colors.hover : .clear))
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .onHover { hovering = $0 }
            .help("New Chat")
            .accessibilityLabel("New Chat")
            .recordLayout("chats-new-chat")
        }
    }

    private func hiddenLine(_ colors: Palette) -> some View {
        let rule = Rectangle().fill(colors.separator).frame(height: 1)
        return HStack(spacing: 8) {
            rule
            Image(systemName: MenuSymbol.chats).font(.system(size: 10, weight: .semibold))
                .foregroundStyle(hovering ? colors.secondary : colors.tertiary)
            if hovering {
                Text("Show Chats").font(.system(size: 10.5, weight: .semibold)).fixedSize()
                    .foregroundStyle(colors.secondary).transition(.opacity)
            }
            rule
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .sidebarHover($hovering)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: hovering)
        .onTapGesture { withAnimation(.ikago) { state.setChatsHidden(false) } }
        .help("Show Chats")
        .recordLayout("show-hidden-chats")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chats hidden")
        .accessibilityHint("Shows the Chats section")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { withAnimation(.ikago) { state.setChatsHidden(false) } }
    }
}

/// The Chats section's glyph: a speech-bubble pair, in the ink around it.
struct ChatsGlyph: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "bubble.left.and.bubble.right")
            .font(.system(size: size * 0.56, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
