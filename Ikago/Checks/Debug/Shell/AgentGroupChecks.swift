#if DEBUG
import AppKit

/// The Agents group: found by role, an older "Agent" group in purple adopted, made on first use, saved with its role and
/// read back from sessions that have none, reopened when an agent opens a tab while the person has it closed, closing it
/// takes its tabs back from the agents while hiding it doesn't, its tabs close for real, and the pill's words follow
/// what the agents do (`AgentLifecycleChecks` has the rest of a run).
/// Run with the fixture server's address, as `agentchecks` does.
@MainActor
enum AgentGroupChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        guard WebProfiles.isTestMode, URL(string: base)?.host == "127.0.0.1" else { return }
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST agentgroup \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let state = browser.state, activity = AgentActivity.shared
        defer {
            activity.stopAll()
            for folder in state.spaceFolders where folder.role == .agents { state.deleteFolder(folder.id) }
            print("IKTEST agentgroupchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
        }
        let claude = AgentIdentity(client: "claude-code")
        // Other checks may have made one already.
        for folder in state.spaceFolders where folder.role == .agents { state.deleteFolder(folder.id) }

        // Saved sessions: a folder without a role reads back plain, one with it keeps it.
        let plain = Data(#"{"id":"f1","name":"Work","spaceID":"00000000-0000-0000-0000-000000000001","isOpen":true}"#.utf8)
        let old = try? JSONDecoder().decode(TabFolder.self, from: plain)
        check(old != nil && old?.role == nil, "a saved group without a role reads back as a plain group")
        var made = TabFolder(name: "Agents", spaceID: state.activeSpaceID)
        made.role = .agents
        let round = (try? JSONEncoder().encode(made)).flatMap { try? JSONDecoder().decode(TabFolder.self, from: $0) }
        check(round?.role == .agents, "the role survives saving")

        // An older profile's "Agent" group in purple becomes the Agents group.
        check(state.agentsFolder == nil, "no Agents group before an agent comes")
        let legacy = state.createFolder(named: "Agent")
        state.setFolderTag(legacy.id, to: .purple)
        let adopted = state.agentsFolderID()
        check(adopted == legacy.id && state.agentsFolder?.id == legacy.id, "an old purple Agent group is adopted, not duplicated")
        check(state.agentsFolder?.name == "Agents" && state.agentsFolder?.tag == nil, "the adopted group is named Agents and loses the purple tag")
        check(state.spaceFolders.filter { $0.role == .agents }.count == 1, "one Agents group per Space")

        // Made on first use, and a plain group called "Agent" in another color is left alone.
        state.deleteFolder(adopted)
        let other = state.createFolder(named: "Agent")
        state.setFolderTag(other.id, to: .blue)
        let fresh = state.agentsFolderID()
        check(fresh != other.id && state.folders.first { $0.id == fresh }?.role == .agents, "a new Agents group is made when none exists")
        check(state.folders.first { $0.id == other.id }?.role == nil, "a blue Agent group made by hand stays a plain group")
        state.deleteFolder(other.id)

        // An agent opens a tab: it lands in the group.
        let first = await AgentActivity.$current.withValue(claude) { try? await AgentBrowser.open(base + "/?agentgroup-1") }
        let tab = first.flatMap { state.tab($0) }
        check(tab?.folderID == fresh && first.map(activity.drives) == true, "the agent's tab opens in the Agents group")
        var overview = AgentOverview(state: state, activity: activity)
        check(overview.agents.count == 1 && overview.title == "Claude Code" && overview.tabsText == "1 tab", "the pill names the agent: \(overview.title)")
        if let first { activity.setPaused(first, true) }
        overview = AgentOverview(state: state, activity: activity)
        check(overview.agents.first?.paused == true && !overview.working, "a paused agent is marked paused, not working")
        if let first { activity.setPaused(first, false) }
        if let first {
            let waiting = Task { await activity.approve(first, action: "Click “Buy now”", host: "shop.example.com") }
            try? await Task.sleep(for: .milliseconds(200))
            overview = AgentOverview(state: state, activity: activity)
            check(overview.title == "1 needs you", "a waiting approval is what the pill says first: \(overview.title)")
            if let approval = activity.approval(for: first) { activity.answer(approval.id, .deny) }
            _ = await waiting.value
        }

        // Closing the group takes its tabs from the agents; the next tab brings it back.
        let ids = state.tabs.filter { $0.folderID == fresh }.map(\.id)
        check(!ids.isEmpty && ids.allSatisfy(activity.drives), "the agent drives every tab of its group")
        browser.hideGroup(fresh)
        check(state.folders.first { $0.id == fresh }?.isClosed == true, "Close Agents Group hides the group")
        check(ids.allSatisfy { !activity.drives($0) }, "closing the group stops the agents driving its tabs")
        check(state.agentsFolder?.isClosed == true, "the group is still the Space's Agents group while closed")
        let second = await AgentActivity.$current.withValue(claude) { try? await AgentBrowser.open(base + "/?agentgroup-2") }
        check(state.folders.first { $0.id == fresh }?.isClosed != true, "an agent opening a tab reopens a closed Agents group")
        check(second.flatMap { state.tab($0) }?.folderID == fresh, "the new tab is in the reopened group")

        // The pill's popover brings a collapsed or closed group back.
        browser.hideGroup(fresh)
        state.showAgentsFolder()
        check(state.folders.first { $0.id == fresh }.map { $0.isClosed != true && $0.isOpen } == true, "Show agent tabs reopens the closed group, expanded")

        // The Top Tabs chip's slot grows with what it draws: when shut, the tabs' icons and count.
        if let group = state.folders.first(where: { $0.id == fresh }) {
            let members = state.tabs(inSubtree: group)
            var shut = group
            shut.isOpen = false
            var open = group
            open.isOpen = true
            check(shut.chipWidth(members: members) > open.chipWidth(members: members),
                  "the Agents chip's slot is wider when shut, for its tabs' icons and count")
        }

        // Hide Agents Group is not Close: the agents keep driving, and nothing sleeps.
        let kept = await AgentActivity.$current.withValue(claude) { try? await AgentBrowser.open(base + "/?agentgroup-3") }
        state.hideAgentsFolder()
        let hidden = state.folders.first { $0.id == fresh }
        check(hidden?.isClosed == true && hidden?.runsHidden == true, "Hide Agents Group hides the group")
        check(kept.map(activity.drives) == true && kept.flatMap { state.tab($0) }?.isHibernating == false,
              "hiding the group keeps the agent driving and the page awake")
        check(AgentPill.isShown(state: state, chrome: browser.chrome), "the status card stays while the group is hidden")
        let more = await AgentActivity.$current.withValue(claude) { try? await AgentBrowser.open(base + "/?agentgroup-4") }
        check(state.folders.first { $0.id == fresh }?.isClosed == true, "an agent opening a tab doesn't reopen a hidden Agents group")
        check(more.flatMap { state.tab($0) }?.folderID == fresh && more.map(activity.drives) == true, "the new tab is in the hidden group, driven")
        if let kept { state.select(kept) }
        check(state.folders.first { $0.id == fresh }.map { $0.isClosed != true && $0.runsHidden == nil } == true,
              "choosing one of its tabs shows the group again")
        state.hideAgentsFolder()
        browser.hideGroup(fresh)
        check(state.folders.first { $0.id == fresh }.map { $0.isClosed == true && $0.runsHidden == nil } == true, "Close Agents Group clears the hidden-on-purpose mark")
        check([kept, more].compactMap { $0 }.allSatisfy { !activity.drives($0) && state.tab($0)?.isHibernating == true },
              "Close Agents Group still stops the agents and puts the pages to sleep")
        let reopened = await AgentActivity.$current.withValue(claude) { try? await AgentBrowser.open(base + "/?agentgroup-5") }
        check(state.folders.first { $0.id == fresh }?.isClosed != true && reopened != nil, "an agent opening a tab reopens a group that was closed")

        // Its tabs close for real, unlike a pinned group's, which only unload.
        if let second {
            state.closeTab(second)
            check(state.tab(second) == nil, "an agent's tab in the Agents group closes, it doesn't just unload")
        }

        // The run's lifecycle: resting, done, and the group fading out.
        await AgentLifecycleChecks.run(browser, base: base, check: check)
    }
}
#endif
