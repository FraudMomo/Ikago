import Foundation

/// The Agents group: the one group per Space where agents open their tabs, so the person always sees where they work.
extension BrowserState {
    /// The active Space's Agents group, if it has one.
    var agentsFolder: TabFolder? { spaceFolders.first { $0.role == .agents } }

    /// The group an agent's new tab opens in: the Space's Agents group, made on first use. A group an earlier version
    /// made (named "Agent", tagged purple) becomes it. A group the person closed comes back, so they see the new tab.
    func agentsFolderID() -> String {
        if let existing = agentsFolder {
            if existing.isClosed == true { reopenFolder(existing.id, selecting: false, expanding: true) }
            return existing.id
        }
        if let index = folders.firstIndex(where: { $0.spaceID == activeSpaceID && $0.name == "Agent" && $0.tagValue == .purple }) {
            folders[index].role = .agents
            folders[index].name = "Agents"
            folders[index].tag = nil
            if folders[index].isClosed == true { reopenFolder(folders[index].id, selecting: false, expanding: true) }
            scheduleSave()
            return folders[index].id
        }
        let folder = createFolder(named: "Agents")
        if let index = folders.firstIndex(where: { $0.id == folder.id }) { folders[index].role = .agents }
        scheduleSave()
        return folder.id
    }

    /// Shows the Agents group again, expanded, for "Show agent tabs".
    func showAgentsFolder() {
        guard let folder = agentsFolder else { return }
        if hidesSpaceGroups { setSpaceGroupsHidden(false) }
        if folder.isClosed == true { reopenFolder(folder.id, selecting: false, expanding: true) }
        else if !folder.isOpen { toggleFolder(folder.id) }
    }
}
