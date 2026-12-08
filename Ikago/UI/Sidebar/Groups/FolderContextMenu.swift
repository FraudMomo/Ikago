import SwiftUI

// MARK: - Group menu
/// The right-click menu of a group: one view for the sidebar header, the Top Tabs chip and the icon rail's tile. Order:
/// show or hide and a new tab in it, organize (name, look, nesting, Space), the group's state (sleep), then what ends it: Ungroup keeps the
/// tabs, Delete closes them. Symbols are `MenuSymbol`'s, as in the tab's menu. Items that can't apply are left out.
struct FolderContextMenu: View {
    let folder: TabFolder
    let state: BrowserState
    weak var commands: BrowserCommands?

    var body: some View {
        if folder.role == .agents { agentsMenu } else { plainMenu }
    }

    private var isHidden: Bool { folder.isClosed == true }
    private var hasAwakeTabs: Bool { state.tabs(in: folder).contains { !$0.isHibernating } }

    private var sleepItem: some View {
        MenuButton("Put Group to Sleep", MenuSymbol.sleep) { commands?.unloadGroup(folder.id) }
    }

    private var deleteItem: some View {
        MenuButton("Delete Group and Close Tabs…", MenuSymbol.delete, role: .destructive) { commands?.deleteGroup(folder.id) }
    }

    /// The Agents group is Ikago's: its name and look are fixed. Hide keeps the agents working out of sight; Close takes
    /// their tabs back and puts them to sleep.
    @ViewBuilder private var agentsMenu: some View {
        let driven = state.tabs(inSubtree: folder).filter { AgentActivity.shared.drives($0.id) }
        if isHidden {
            MenuButton("Show Agents Group", MenuSymbol.show) { withAnimation(.ikago) { state.reopenFolder(folder.id) } }
        }
        if !driven.isEmpty {
            MenuButton("Show Agent Status", MenuSymbol.agent) { commands?.showAgentStatus() }
            MenuButton("Stop Agents Here", MenuSymbol.stopAgent) { for tab in driven { AgentActivity.shared.stop(tab.id) } }
        }
        if hasAwakeTabs {
            Divider()
            sleepItem
        }
        Divider()
        if !isHidden {
            MenuButton("Hide Agents Group", MenuSymbol.hide) { withAnimation(.ikago) { state.hideAgentsFolder() } }
        }
        if !isHidden || folder.runsHidden == true {
            MenuButton("Close Agents Group", MenuSymbol.close) { withAnimation(.ikago) { commands?.hideGroup(folder.id) } }
        }
        deleteItem
    }

    @ViewBuilder private var plainMenu: some View {
        if isHidden {
            MenuButton("Show Group", MenuSymbol.show) { withAnimation(.ikago) { state.reopenFolder(folder.id) } }
        } else {
            MenuButton("Hide Group", MenuSymbol.hide) { withAnimation(.ikago) { commands?.hideGroup(folder.id) } }
            if folder.live == nil { MenuButton("New Tab in Group", MenuSymbol.newTab) { commands?.newTab(inGroup: folder.id) } }
        }
        if folder.live != nil {
            Divider()
            MenuButton("Refresh Now", MenuSymbol.refresh) { Task { await state.refreshLiveFolder(folder.id) } }
            MenuButton("Edit Source…", MenuSymbol.liveFolder) { commands?.editLiveSource(folder.id) }
            MenuButton("Convert to Regular Folder", MenuSymbol.group) { withAnimation(.ikago) { state.convertLiveFolder(folder.id) } }
        }
        Divider()
        MenuButton("Rename Group…", MenuSymbol.rename) { commands?.renameFolder(folder.id) }
        MenuButton("Icon and Color…", MenuSymbol.appearance) { commands?.customizeFolder(folder.id) }
        MenuButton("New Group Inside", MenuSymbol.newGroup) {
            let child = withAnimation(.ikago) { state.createFolder(named: "New Group", parentID: folder.id) }
            commands?.renameFolder(child.id)
        }
        nestingMenu
        spaceMenu
        if hasAwakeTabs {
            Divider()
            sleepItem
        }
        Divider()
        // Hide keeps the group and its tabs for later; Ungroup keeps the tabs; Delete closes them with the group.
        MenuButton("Ungroup", MenuSymbol.ungroup) { withAnimation(.ikago) { state.deleteFolder(folder.id) } }
        deleteItem
    }

    /// Where the group can go in the group tree, like a tab's Move to Group.
    @ViewBuilder private var nestingMenu: some View {
        let targets = state.folderMoveTargets(for: folder.id)
        if !targets.isEmpty || folder.parentID != nil {
            SymbolMenu(title: "Move to Group", symbol: MenuSymbol.group) {
                ForEach(targets) { target in
                    MenuButton(target.name, MenuSymbol.group(target)) { withAnimation(.ikago) { state.moveFolder(folder.id, into: target.id) } }
                }
                if let parent = folder.parentID {
                    if !targets.isEmpty { Divider() }
                    // Right after the group it leaves, one level up.
                    MenuButton("Move Out of Group", MenuSymbol.moveOutOfGroup) {
                        withAnimation(.ikago) { state.placeFolder(folder.id, relativeTo: parent, after: true) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var spaceMenu: some View {
        if state.spaces.count > 1 {
            SymbolMenu(title: "Move to Space", symbol: MenuSymbol.moveToSpace) {
                ForEach(state.spaces.filter { $0.id != folder.spaceID }) { space in
                    Button { withAnimation(.ikago) { state.moveFolder(folder.id, toSpace: space.id) } } label: {
                        SpaceMenuLabel(space: space)
                    }
                }
            }
        }
    }
}
