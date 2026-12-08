import SwiftUI

/// The Chats section's menu: on its header in the sidebar and the icon sidebar, and on the chip in Top Tabs. Folding it,
/// moving it up or down the sidebar (not where it has no place of its own, the tab row), hiding it. Hidden, it offers
/// to show it again.
struct ChatsSectionMenu: View {
    let state: BrowserState

    var body: some View {
        if state.chatsHidden {
            MenuButton("Show Chats Section", MenuSymbol.show) { withAnimation(.ikago) { state.setChatsHidden(false) } }
        } else {
            MenuButton(state.chatsCollapsed ? "Expand Chats" : "Collapse Chats", MenuSymbol.chats) {
                withAnimation(.ikago) { state.setChatsCollapsed(!state.chatsCollapsed) }
            }
            if !state.chatsInTabRow {
                Divider()
                if state.chatsPosition.moved(by: -1) != nil {
                    MenuButton("Move Up", MenuSymbol.moveUp) { withAnimation(.ikago) { state.moveChatsSection(by: -1) } }
                }
                if state.chatsPosition.moved(by: 1) != nil {
                    MenuButton("Move Down", MenuSymbol.moveDown) { withAnimation(.ikago) { state.moveChatsSection(by: 1) } }
                }
            }
            if !state.chatsInTabRow {
                MenuButton(state.chatsOnCard ? "Hide Background" : "Show Background", MenuSymbol.chats) {
                    withAnimation(.ikago) { state.setChatsOnCard(!state.chatsOnCard) }
                }
            }
            Divider()
            MenuButton("Hide Chats Section", MenuSymbol.hide) { withAnimation(.ikago) { state.setChatsHidden(true) } }
        }
    }
}
