import AppKit

/// What happens to a window's Agents group when its agents are done (`AgentActivity.finish`): it fades out of the
/// window (hidden, its pages still awake), and a little later its pages go to sleep. Nothing is closed or lost: the
/// next agent that opens a tab brings the group back, and the person can show it from the hidden groups any time.
@MainActor
enum AgentWindDown {
    /// How long a hidden Agents group keeps its pages awake once its agents are done, before they sleep.
    static var sleepAfter = Duration.seconds(60)
    /// How long an untouched agent tab stays open after its agents finish, before closing automatically.
    static var closeAfter = Duration.seconds(300)
    private static var sleeping: [String: Task<Void, Never>] = [:]
    private static var closing: [String: Task<Void, Never>] = [:]
    private static var userTouched: Set<String> = []

    /// Marks an agent tab as touched by the person so auto-close spares it.
    static func markUserTouched(_ tabID: String) {
        userTouched.insert(tabID)
    }

    /// Cancels wind-down tasks when an agent adopts or re-adopts a tab in its Agents group.
    static func noteAdopted(_ tabID: String) {
        guard let window = BrowserWindows.owner(of: tabID),
              let folderID = window.state.tab(tabID)?.folderID else { return }
        sleeping.removeValue(forKey: folderID)?.cancel()
        closing.removeValue(forKey: folderID)?.cancel()
    }

    static func clearTab(_ tabID: String) {
        userTouched.remove(tabID)
    }

    /// Tabs just released from an agent: each Agents group they were in winds down, unless another agent still works there.
    /// If the person is looking at one of its pages, the group stays visible; tabs the person touched stay open.
    static func released(_ tabIDs: [String]) {
        var groups: [(window: BrowserWindowController, folderID: String)] = []
        for id in tabIDs {
            guard let window = BrowserWindows.owner(of: id) else { continue }
            if window.state.visibleTabIDs.contains(id) {
                userTouched.insert(id)
            }
            guard let folderID = window.state.tab(id)?.folderID,
                  window.state.folders.first(where: { $0.id == folderID })?.role == .agents,
                  !groups.contains(where: { $0.folderID == folderID }) else { continue }
            groups.append((window, folderID))
        }
        for group in groups { windDown(group.window, group.folderID) }
    }

    private static func windDown(_ window: BrowserWindowController, _ folderID: String) {
        let state = window.state
        guard let folder = state.folders.first(where: { $0.id == folderID }), isIdle(state, folder) else { return }
        let viewing = state.tabs(inSubtree: folder).contains { state.visibleTabIDs.contains($0.id) }
        if !viewing {
            if folder.isClosed != true { AgentActivity.animate { state.hideFolder(folderID, keepingRunning: true) } }
            sleeping[folderID]?.cancel()
            sleeping[folderID] = Task { [weak window] in
                try? await Task.sleep(for: sleepAfter)
                guard !Task.isCancelled, let window else { return }
                sleeping[folderID] = nil
                sleep(window, folderID)
            }
        }
        closing[folderID]?.cancel()
        closing[folderID] = Task { [weak window] in
            try? await Task.sleep(for: closeAfter)
            guard !Task.isCancelled, let window else { return }
            closing[folderID] = nil
            closeUntouched(window, folderID)
        }
    }

    /// Its pages sleep, unless the person showed the group again meanwhile or an agent came back to it.
    private static func sleep(_ window: BrowserWindowController, _ folderID: String) {
        guard let folder = window.state.folders.first(where: { $0.id == folderID }), folder.isClosed == true,
              isIdle(window.state, folder) else { return }
        window.unloadGroup(folderID)
    }

    /// Closes idle agent tabs that the person never looked at or interacted with.
    private static func closeUntouched(_ window: BrowserWindowController, _ folderID: String) {
        let state = window.state
        guard let folder = state.folders.first(where: { $0.id == folderID }), isIdle(state, folder) else { return }
        for tab in state.tabs(inSubtree: folder) {
            guard !state.visibleTabIDs.contains(tab.id), !userTouched.contains(tab.id),
                  !AgentActivity.shared.drives(tab.id) else { continue }
            state.closeTab(tab.id)
        }
    }

    private static func isIdle(_ state: BrowserState, _ folder: TabFolder) -> Bool {
        !state.tabs(inSubtree: folder).contains { AgentActivity.shared.drives($0.id) }
    }
}
