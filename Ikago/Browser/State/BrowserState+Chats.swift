import Foundation

/// The Chats section: pinned tabs on AI chat sites (`ChatSites`) and Ikago's assistant, kept together in a section of
/// their own instead of among Essentials or the pinned rows. A chat is a pinned tab with `TabItem.inChats`, so it keeps
/// every pinned tab's rules (closing only puts it to sleep) and old sessions, which lack the field, restore as before.
/// Nothing is added on its own: a tab joins by the person's choice (its menu, a drop on the section, Add to Chats).
///
/// The section is a row of the sidebar's list (`SidebarOutline.Row.Kind.chats`) at `chatsPosition`, in the full sidebar
/// and the icon sidebar. Under Top Tabs it is in the icon sidebar too, unless pinned tabs lead the tab row (Essentials
/// off, or no sidebar to slide in): then the chats are tiles after the pinned tabs there (`chatsInTabRow`).
extension BrowserState {
    var chatTabs: [TabItem] { spaceTabs.filter(\.inChats) }

    /// The chats lead Top Tabs' tab row, with the pinned tabs, rather than sitting in the sidebar's list.
    var chatsInTabRow: Bool { usesTabsLayout && pinsInTabRow }
    /// The sidebar's list has the section: the Space has chats and the list is where they show.
    var listsChats: Bool { !chatTabs.isEmpty && !chatsInTabRow }

    var chatsPosition: ChatsPosition { browserPreferences.chatsPosition ?? .belowEssentials }
    var chatsCollapsed: Bool { browserPreferences.chatsCollapsed == true }
    var chatsHidden: Bool { browserPreferences.chatsHidden == true }
    var chatsOnCard: Bool { browserPreferences.chatsCard == true }

    /// What the section's header says while it is folded: the chats' counts added up, or a dot when only some have news.
    var chatsAttention: TabAttention {
        let news = chatTabs.map { $0.attention.visible(whileActive: $0.id == activeTabID) }
        let total = news.reduce(0) { total, item in if case .count(let number) = item { total + number } else { total } }
        return total > 0 ? .count(min(total, TabAttention.largest)) : news.contains(.dot) ? .dot : .none
    }

    // MARK: Membership

    /// A tab on a chat site that isn't in Chats yet and isn't part of a split view.
    func canAddToChats(_ tab: TabItem) -> Bool {
        !tab.inChats && splitGroup(of: tab.id) == nil && ChatSites.matches(tab.url)
    }

    /// Pins the tab (out of its group, Essentials or the list) into Chats, after the others, and shows the section.
    func addToChats(_ id: String) {
        guard let tab = tab(id), canAddToChats(tab) else { return }
        move(id, before: nil, pinned: true)
        tab.pinAsRow = false
        tab.pinAfterFolderID = nil
        tab.pinAboveGrid = false
        tab.inChats = true
        browserPreferences.chatsHidden = nil
        scheduleSave()
    }

    /// A new chat on that site (`ChatSites.starts`), in front and in Chats.
    func newChat(at url: String) {
        guard let tab = newTab(url: url) else { return }
        addToChats(tab.id)
    }

    /// Takes the tab out of Chats; it stays pinned, as an Essentials tile or a pinned row (as Pin Tab makes it).
    func removeFromChats(_ id: String) {
        guard tab(id)?.inChats == true else { return }
        movePin(id, intoGrid: presentsSidebarPinGrid && !usesTabsLayout)
    }

    /// Puts a chat before another (nil: last).
    func moveChat(_ id: String, before target: String?) {
        guard tab(id)?.inChats == true else { return }
        move(id, before: target, pinned: true)
    }

    // MARK: The section

    func setChatsCollapsed(_ collapsed: Bool) {
        browserPreferences.chatsCollapsed = collapsed ? true : nil
        scheduleSave()
    }

    func setChatsOnCard(_ card: Bool) {
        browserPreferences.chatsCard = card ? true : nil
        scheduleSave()
    }

    func setChatsHidden(_ hidden: Bool) {
        browserPreferences.chatsHidden = hidden ? true : nil
        scheduleSave()
    }

    func setChatsPosition(_ position: ChatsPosition) {
        browserPreferences.chatsPosition = position == .belowEssentials ? nil : position
        scheduleSave()
    }

    /// Moves the section up (`-1`) or down (`1`) the sidebar by one position; nothing at the end.
    func moveChatsSection(by step: Int) {
        if let next = chatsPosition.moved(by: step) { setChatsPosition(next) }
    }
}
