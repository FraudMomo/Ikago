import AppKit

/// What happens to a window's Agents group when its agents are done (`AgentActivity.finish`): it fades out of the
/// window (hidden, its pages still awake), and a little later its pages go to sleep. Nothing is closed or lost: the
/// next agent that opens a tab brings the group back, and the person can show it from the hidden groups any time.
@MainActor
enum AgentWindDown {
    /// How long a hidden Agents group keeps its pages awake once its agents are done, before they sleep.
    static var sleepAfter = Duration.seconds(60)
    private static var sleeping: [String: Task<Void, Never>] = [:]

    /// Tabs just released from an agent: each Agents group they were in winds down, unless another agent still works there
    /// or the person is looking at one of its pages (it stays until they leave: hiding it would switch their tab).
    static func released(_ tabIDs: [String]) {
        var groups: [(window: BrowserWindowController, folderID: String)] = []
        for id in tabIDs {
            guard let window = BrowserWindows.owner(of: id), let folderID = window.state.tab(id)?.folderID,
                  window.state.folders.first(where: { $0.id == folderID })?.role == .agents,
                  !groups.contains(where: { $0.folderID == folderID }) else { continue }
            groups.append((window, folderID))
        }
        for group in groups { windDown(group.window, group.folderID) }
    }

    private static func windDown(_ window: BrowserWindowController, _ folderID: String) {
        let state = window.state
        guard let folder = state.folders.first(where: { $0.id == folderID }), isIdle(state, folder),
              !state.tabs(inSubtree: folder).contains(where: { state.visibleTabIDs.contains($0.id) }) else { return }
        if folder.isClosed != true { AgentActivity.animate { state.hideFolder(folderID, keepingRunning: true) } }
        sleeping[folderID]?.cancel()
        sleeping[folderID] = Task { [weak window] in
            try? await Task.sleep(for: sleepAfter)
            guard !Task.isCancelled, let window else { return }
            sleeping[folderID] = nil
            sleep(window, folderID)
        }
    }

    /// Its pages sleep, unless the person showed the group again meanwhile or an agent came back to it.
    private static func sleep(_ window: BrowserWindowController, _ folderID: String) {
        guard let folder = window.state.folders.first(where: { $0.id == folderID }), folder.isClosed == true,
              isIdle(window.state, folder) else { return }
        window.unloadGroup(folderID)
    }

    private static func isIdle(_ state: BrowserState, _ folder: TabFolder) -> Bool {
        !state.tabs(inSubtree: folder).contains { AgentActivity.shared.drives($0.id) }
    }
}
