import SwiftUI

/// A chat in the full sidebar's Chats section: a tab's row (`TabRowView`) with the time the person was last in it at its
/// end, and a tab's usual click, menu, drag and peek.
struct ChatRow: View {
    let tab: TabItem
    let state: BrowserState
    let chrome: ChromeModel
    let colors: Palette
    weak var commands: BrowserCommands?
    var onSelection: (() -> Void)? = nil

    var body: some View {
        TabRowView(tab: tab, isActive: tab.id == state.activeTabID, isInSplit: false, colors: colors, commands: commands,
                   time: tab.lastUsed, marksSleep: false, height: ChatsLayout.row)
            .onTapGesture {
                TabClick.handle(tab, state: state, chrome: chrome, commands: commands) {
                    withAnimation(.ikago) { state.select(tab.id) }
                    onSelection?()
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(tab.spokenTitle)
            .accessibilityAddTraits(.isButton)
            .recordLayout("chat-row-\(tab.id)")
            .contextMenu { TabContextMenu(tab: tab, state: state, commands: commands) }
            .onMiddleClick { withAnimation(.ikago) { commands?.closeTab(tab.id) } }
            .onDrag {
                chrome.beginTabDrag(tab.id)
                return TabDrag.provider(tab.id)
            }
    }
}

/// The time at a chat's end, as short as it can be: the time today, "Yesterday", the weekday this week, else the date.
enum ChatTime {
    static func label(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if let days = calendar.dateComponents([.day], from: date, to: now).day, days < 7 {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
}
