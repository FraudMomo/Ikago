import SwiftUI
import AppKit

// MARK: - Tab menu
/// The right-click menu of a tab: one view for the sidebar row, the essentials tile, Top Tabs, the icon rail and the
/// split row's chips, so it reads the same everywhere. Order: make or open, organize (pin, split, group, Space, window),
/// the tab's state (sound, sleep), copy, then closing. Several selected tabs have `SelectedTabsMenu`, with the same
/// names and symbols (`MenuSymbol`). Items that can't apply are left out, not greyed.
struct TabContextMenu: View {
    let tab: TabItem
    let state: BrowserState
    weak var commands: BrowserCommands?

    var body: some View {
        let selection = commands?.tabSelection(including: tab.id) ?? [tab.id]
        if selection.count > 1 { SelectedTabsMenu(ids: selection, state: state, commands: commands) } else { single }
    }

    @ViewBuilder private var single: some View {
        MenuButton("Duplicate Tab", MenuSymbol.duplicate) { state.newTab(url: tab.url, after: tab.id) }
        Divider()
        pinItems
        splitItems
        groupMenu
        spaceMenu
        moreMenu
        Divider()
        stateItems
        Divider()
        MenuButton("Copy Link", MenuSymbol.copyLink) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(tab.url, forType: .string)
        }
        // Closing a pinned tab, or one in a pinned group, only puts it to sleep (it stays), so Put Tab to Sleep is its close.
        if !(tab.pinned || state.isInPinnedFolder(tab)) {
            Divider()
            MenuButton("Close Tab", MenuSymbol.close, role: .destructive) { commands?.closeTab(tab.id) }
        }
    }

    // MARK: Parts

    /// With essentials in the sidebar a tab can be pinned two ways, a row in the list or a tile in the grid, so the menu
    /// offers both and moves between them; otherwise there is one kind of pin. Split tabs pin as rows only. A chat site's
    /// tab can join the Chats section too, and a chat leaves it.
    @ViewBuilder var pinItems: some View {
        let offersEssentials = state.presentsSidebarPinGrid && !state.usesTabsLayout && state.splitGroup(of: tab.id) == nil
        if tab.inChats {
            MenuButton("Remove from Chats", MenuSymbol.chats) { withAnimation(.ikagoQuick) { state.removeFromChats(tab.id) } }
            pinToggle
        } else if !offersEssentials {
            pinToggle
            addToChats
        } else if !tab.pinned {
            pinToggle
            addToEssentials
            addToChats
        } else if tab.pinAsRow {
            addToEssentials
            addToChats
            pinToggle
        } else {
            MenuButton("Move to Pinned Tabs", MenuSymbol.pin) { withAnimation(.ikagoQuick) { state.movePin(tab.id, intoGrid: false) } }
            addToChats
            MenuButton("Remove from Essentials", MenuSymbol.unpin) { withAnimation(.ikagoQuick) { state.togglePin(tab.id) } }
        }
    }

    @ViewBuilder private var addToChats: some View {
        if state.canAddToChats(tab) {
            MenuButton("Add to Chats", MenuSymbol.chats) { withAnimation(.ikagoQuick) { state.addToChats(tab.id) } }
        }
    }

    private var pinToggle: some View {
        MenuButton(tab.pinned ? "Unpin Tab" : "Pin Tab", tab.pinned ? MenuSymbol.unpin : MenuSymbol.pin) {
            withAnimation(.ikagoQuick) { state.togglePin(tab.id) }
        }
    }

    private var addToEssentials: some View {
        MenuButton("Add to Essentials", MenuSymbol.essentials) { withAnimation(.ikagoQuick) { state.movePin(tab.id, intoGrid: true) } }
    }

    @ViewBuilder private var splitItems: some View {
        if let group = state.splitGroup(of: tab.id) {
            MenuButton("Remove from Split View", MenuSymbol.removeFromSplit) { withAnimation(.ikago) { state.separate(tab.id) } }
            if group.count > 2 {
                MenuButton("Separate Tabs", MenuSymbol.closeSplit) { withAnimation(.ikago) { state.unsplitGroup(containing: group[0]) } }
            }
        } else if tab.id != state.activeTabID {
            MenuButton("Open in Split View", MenuSymbol.split) { withAnimation(.ikago) { commands?.splitWith(tab.id) } }
        }
    }

    @ViewBuilder private var groupMenu: some View {
        if !tab.pinned {
            SymbolMenu(title: "Move to Group", symbol: MenuSymbol.group) {
                ForEach(state.orderedSpaceFolders.filter { $0.id != tab.folderID }) { folder in
                    MenuButton(folder.name, MenuSymbol.group(folder)) { state.moveToFolder(tab.id, folderID: folder.id) }
                }
                MenuButton("New Group…", MenuSymbol.newGroup) { commands?.newFolder(with: tab.id) }
                if tab.folderID != nil {
                    Divider()
                    MenuButton("Remove from Group", MenuSymbol.removeFromGroup) { state.moveToFolder(tab.id, folderID: nil) }
                }
            }
        }
    }

    @ViewBuilder private var spaceMenu: some View {
        if state.spaces.count > 1 {
            SymbolMenu(title: "Move to Space", symbol: MenuSymbol.moveToSpace) {
                ForEach(state.spaces.filter { $0.id != tab.spaceID }) { space in
                    Button { withAnimation(.ikago) { state.moveTab(tab.id, toSpace: space.id) } } label: {
                        SpaceMenuLabel(space: space)
                    }
                }
            }
        }
    }

    /// The rarer ways to open the tab somewhere else.
    @ViewBuilder private var moreMenu: some View {
        let canMove = !state.isPrivate && state.tabs.count > 1
        let canOpenPrivately = AddressResolver.isWebURL(tab.url)
        if canMove || canOpenPrivately {
            SymbolMenu(title: "More", symbol: MenuSymbol.more) {
                if canMove { MenuButton("Move to New Window", MenuSymbol.moveToWindow) { commands?.moveToNewWindow(tab.id) } }
                if canOpenPrivately { MenuButton("Open in Private Window", MenuSymbol.privateWindow) { commands?.openInPrivateWindow(tab.url) } }
            }
        }
    }

    /// Reloads the page now and then and shows a dot when its text changed. Web pages, never in a private window.
    @ViewBuilder private var watchMenu: some View {
        if !state.isPrivate && AddressResolver.isWebURL(tab.url) {
            SymbolMenu(title: "Watch for Changes", symbol: MenuSymbol.watch) {
                ForEach(WatchInterval.offered, id: \.self) { interval in
                    Toggle(interval.title, isOn: Binding(get: { tab.watch == interval }, set: { _ in state.watch(tab.id, every: interval) }))
                }
                if tab.watch != nil {
                    Divider()
                    MenuButton("Stop Watching", MenuSymbol.stopWatching) { state.watch(tab.id, every: nil) }
                }
            }
        }
    }

    @ViewBuilder private var stateItems: some View {
        MenuButton(tab.isMuted ? "Unmute Tab" : "Mute Tab", tab.isMuted ? MenuSymbol.unmute : MenuSymbol.mute) { commands?.toggleMute(tab.id) }
        watchMenu
        if !tab.isUnloaded {
            MenuButton("Put Tab to Sleep", MenuSymbol.sleep) { commands?.unloadTab(tab.id) }
        }
    }
}

// MARK: - Several tabs
/// The menu for several selected tabs (`TabClick`): everything acts on all of them.
struct SelectedTabsMenu: View {
    let ids: [String]
    let state: BrowserState
    weak var commands: BrowserCommands?

    var body: some View {
        MenuButton("New Group with \(ids.count) Tabs…", MenuSymbol.newGroup) { commands?.newFolder(withTabs: ids) }
        SymbolMenu(title: "Move \(ids.count) Tabs to Group", symbol: MenuSymbol.group) {
            ForEach(state.orderedSpaceFolders) { folder in
                MenuButton(folder.name, MenuSymbol.group(folder)) { withAnimation(.ikago) { commands?.moveTabs(ids, toFolder: folder.id) } }
            }
            Divider()
            MenuButton("Remove from Group", MenuSymbol.removeFromGroup) { withAnimation(.ikago) { commands?.moveTabs(ids, toFolder: nil) } }
        }
        if state.spaces.count > 1 {
            SymbolMenu(title: "Move \(ids.count) Tabs to Space", symbol: MenuSymbol.moveToSpace) {
                ForEach(state.spaces.filter { $0.id != state.activeSpaceID }) { space in
                    Button { withAnimation(.ikago) { state.moveTabs(ids, toSpace: space.id) } } label: {
                        SpaceMenuLabel(space: space)
                    }
                }
            }
        }
        if !state.isPrivate && ids.count < state.tabs.count {
            MenuButton("Move \(ids.count) Tabs to New Window", MenuSymbol.moveToWindow) { commands?.moveTabsToNewWindow(ids) }
        }
        Divider()
        MenuButton("Close \(ids.count) Tabs", MenuSymbol.close, role: .destructive) { withAnimation(.ikago) { commands?.closeTabs(ids) } }
    }
}
