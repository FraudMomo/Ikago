import Foundation

/// The Agents group: the one group per Space where agents open their tabs, so the person always sees where they work.
extension BrowserState {
    /// The active Space's Agents group, if it has one.
    var agentsFolder: TabFolder? { spaceFolders.first { $0.role == .agents } }

    /// The group an agent's new tab opens in: the Space's Agents group, made on first use. A group an earlier version
    /// made (named "Agent", tagged purple) becomes it. A group the person closed, or that faded out when its agents were
    /// done, comes back so they see the new tab; one they hid on purpose (`hideAgentsFolder`) stays hidden, and the new
    /// tab opens in it, awake.
    func agentsFolderID() -> String {
        if let existing = agentsFolder {
            if existing.isClosed == true, existing.runsHidden != true { reopenFolder(existing.id, selecting: false, expanding: true) }
            return existing.id
        }
        if let index = folders.firstIndex(where: { $0.spaceID == activeSpaceID && $0.name == "Agent" && $0.tagValue == .purple }) {
            folders[index].role = .agents
            folders[index].name = "Agents"
            folders[index].tag = nil
            if folders[index].isClosed == true, folders[index].runsHidden != true {
                reopenFolder(folders[index].id, selecting: false, expanding: true)
            }
            scheduleSave()
            return folders[index].id
        }
        let folder = createFolder(named: "Agents")
        if let index = folders.firstIndex(where: { $0.id == folder.id }) { folders[index].role = .agents }
        scheduleSave()
        return folder.id
    }

    /// Hide Agents Group: it leaves the tab row, the sidebar and the rail like any hidden group, but its pages stay
    /// awake and the agents keep working in them (`hideFolder(keepingRunning:)`). The status card stays, and Show Agents
    /// Group, the hidden-groups menu or choosing one of its tabs brings it back.
    func hideAgentsFolder() {
        guard let folder = agentsFolder, folder.isClosed != true else { return }
        hideFolder(folder.id, keepingRunning: true)
        if let index = folders.firstIndex(where: { $0.id == folder.id }) { folders[index].runsHidden = true }
    }

    /// The Agents group's header or chip is on screen, with the marks of the agents driving its tabs: the full sidebar
    /// or the Top Tabs row lists groups, and the group is neither hidden nor tucked away with all groups. Every tab an
    /// agent drives in this window must be in it, or something of the agents' work isn't shown there.
    func agentsGroupShowsAgents(_ activity: AgentActivity) -> Bool {
        guard let folder = agentsFolder, folder.isClosed != true else { return false }
        let listed = usesTabsLayout ? showsGroupsInTopBar : (showsSidebarFooter && !hidesSpaceGroups)
        guard listed else { return false }
        let inGroup = Set(tabs(inSubtree: folder).map(\.id))
        return tabs.allSatisfy { !activity.drives($0.id) || inGroup.contains($0.id) }
    }

    /// Shows the Agents group again, expanded, for "Show agent tabs".
    func showAgentsFolder() {
        guard let folder = agentsFolder else { return }
        if hidesSpaceGroups { setSpaceGroupsHidden(false) }
        if folder.isClosed == true { reopenFolder(folder.id, selecting: false, expanding: true) }
        else if !folder.isOpen { toggleFolder(folder.id) }
    }
}
