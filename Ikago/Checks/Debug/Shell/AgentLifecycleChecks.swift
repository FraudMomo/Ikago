#if DEBUG
import AppKit

/// An agent's run end to end over HTTP, with the timings shortened: its cards rest when it goes quiet and come back when
/// it acts or needs the person, the done tool, its session ending (DELETE) or a long silence makes it done, a done agent's Agents group
/// fades out and then sleeps (unless the person showed it again), and a group the person hid keeps working in the
/// background. Called by `AgentGroupChecks`.
@MainActor
enum AgentLifecycleChecks {
    static func run(_ browser: BrowserWindowController, base: String, check: (Bool, String) -> Void) async {
        let state = browser.state, activity = AgentActivity.shared
        let saved = (AgentActivity.restAfter, AgentActivity.doneAfter, AgentWindDown.sleepAfter, AgentWindDown.closeAfter)
        let layout = (state.browserPreferences.sidebarTopTabs, state.browserPreferences.sidebarCompact, state.sidebarVisible)
        let access = state.browserPreferences.agentAccess
        defer {
            (AgentActivity.restAfter, AgentActivity.doneAfter, AgentWindDown.sleepAfter, AgentWindDown.closeAfter) = saved
            (state.browserPreferences.sidebarTopTabs, state.browserPreferences.sidebarCompact, state.sidebarVisible) = layout
            activity.stopAll()
            state.browserPreferences.agentAccess = access
            BrowserSecurity.shared.apply(state.browserPreferences)
            AgentServer.shared.update()
        }
        AgentActivity.restAfter = .milliseconds(500)
        AgentActivity.doneAfter = .milliseconds(2000)
        AgentWindDown.sleepAfter = .milliseconds(1500)
        AgentWindDown.closeAfter = .seconds(30)
        // The full sidebar, where the Agents group's header shows the agents.
        state.browserPreferences.sidebarTopTabs = nil
        state.browserPreferences.sidebarCompact = nil
        state.sidebarVisible = true
        state.browserPreferences.agentAccess = true
        BrowserSecurity.shared.apply(state.browserPreferences)
        AgentServer.shared.update()
        for _ in 0..<50 where AgentServer.shared.endpoint == nil { try? await Task.sleep(for: .milliseconds(50)) }
        guard let endpoint = AgentServer.shared.endpoint.flatMap(URL.init(string:)) else { return check(false, "the agent server is listening") }
        let bearer = "Bearer " + AgentCredentials.token

        func send(_ method: String, _ body: String?, session: String?, token: String? = bearer) async -> (status: Int, session: String?) {
            var request = URLRequest(url: endpoint)
            request.httpMethod = method
            request.httpBody = body.map { Data($0.utf8) }
            if let token { request.setValue(token, forHTTPHeaderField: "Authorization") }
            if let session { request.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
            guard let (_, response) = try? await URLSession.shared.data(for: request), let http = response as? HTTPURLResponse else { return (0, nil) }
            return (http.statusCode, http.value(forHTTPHeaderField: "Mcp-Session-Id"))
        }
        func connect() async -> String? {
            await send("POST", #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","clientInfo":{"name":"claude-code"}}}"#, session: nil).session
        }
        /// What a tool answers, as text.
        func call(_ session: String, _ name: String, _ arguments: [String: Any] = [:]) async -> String {
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            let body: [String: Any] = ["jsonrpc": "2.0", "id": 3, "method": "tools/call",
                                       "params": ["name": name, "arguments": arguments]]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            request.setValue(bearer, forHTTPHeaderField: "Authorization")
            request.setValue(session, forHTTPHeaderField: "Mcp-Session-Id")
            guard let (data, _) = try? await URLSession.shared.data(for: request) else { return "" }
            return String(decoding: data, as: UTF8.self)
        }
        func ping(_ session: String) async { _ = await send("POST", #"{"jsonrpc":"2.0","id":9,"method":"ping"}"#, session: session) }
        /// The agent opens a tab through the MCP session: the tab it drives, in the Agents group.
        func open(_ session: String, _ name: String) async -> TabItem? {
            let known = Set(state.tabs.map(\.id))
            _ = await send("POST", #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"tab_open","arguments":{"url":"\#(base)/?\#(name)"}}}"#, session: session)
            return state.tabs.first { !known.contains($0.id) && activity.drives($0.id) }
        }
        func folder() -> TabFolder? { state.agentsFolder }
        /// The flowing rainbows drawn in the window, and how many of them are animating now (a hidden window runs none).
        func glows() -> (views: Int, running: Int) {
            func find(_ view: NSView) -> [RainbowFlowView] { (view as? RainbowFlowView).map { [$0] } ?? view.subviews.flatMap(find) }
            let found = browser.window?.contentView.map(find) ?? []
            return (found.count, found.filter { $0.isAnimating }.count)
        }
        let visible = browser.window?.occlusionState.contains(.visible) == true
        func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
        func reset() {
            activity.stopAll()
            for folder in state.spaceFolders where folder.role == .agents {
                for tab in state.tabs(inSubtree: folder) { state.closeTab(tab.id) }
                state.deleteFolder(folder.id)
            }
        }
        reset()

        // Resting: quiet for `restAfter`, the bar and the card go away while the group shows the agents.
        guard let one = await connect(), let first = await open(one, "life-1") else { return check(false, "an agent connects and opens a tab") }
        check(!activity.isResting(first.id) && !activity.allResting(in: state), "an agent that just acted isn't resting")
        check(AgentPill.isShown(state: state, chrome: browser.chrome), "the status card shows while an agent works")
        check(state.agentsGroupShowsAgents(activity), "the open sidebar's Agents group shows the agents")
        await wait(250)
        check(activity.isUsing([first]) && glows().views == 1 && (!visible || glows().running == 1),
              "while the agent works the Agents group glows: one rainbow, flowing (\(glows()))")
        await wait(750)
        check(activity.isResting(first.id) && activity.allResting(in: state), "a quiet agent rests")
        check(!activity.isUsing([first]) && glows().views == 0 && glows().running == 0,
              "resting, the glow is gone: no rainbow view, nothing animating (\(glows()))")
        check(!AgentPill.isShown(state: state, chrome: browser.chrome), "resting with the group showing the agents: the status card goes away")
        check(activity.drives(first.id), "a resting agent still drives its tab")
        browser.chrome.showsAgentList = true
        check(AgentPill.isShown(state: state, chrome: browser.chrome), "an opened status card stays while it is open")
        browser.chrome.showsAgentList = false
        await ping(one)
        check(!activity.isResting(first.id) && AgentPill.isShown(state: state, chrome: browser.chrome), "any request from the agent brings its cards back")
        await wait(250)
        check(glows().views == 1, "and the glow with them (\(glows()))")
        activity.setPaused(first.id, true)
        await wait(700)
        check(!activity.isUsing([first]) && glows().views == 0, "a paused agent doesn't glow (\(glows()))")
        activity.setPaused(first.id, false)
        await wait(1000)
        check(activity.isResting(first.id), "and it rests again when it goes quiet")
        let asking = Task { await activity.approve(first.id, action: "Click “Buy now”", host: "shop.example.com") }
        await wait(200)
        check(!activity.isResting(first.id), "an approval waiting brings the bar back at once")
        if let approval = activity.approval(for: first.id) { activity.answer(approval.id, .deny) }
        _ = await asking.value

        // Hide Agents Group: the card stays, since the group no longer shows the agents.
        state.hideAgentsFolder()
        check(activity.allResting(in: state) && state.agentsGroupShowsAgents(activity) == false, "a hidden group doesn't show the agents")
        check(AgentPill.isShown(state: state, chrome: browser.chrome), "resting with the group hidden: the status card stays")
        check(folder()?.runsHidden == true && !first.isHibernating && activity.drives(first.id), "hiding keeps the page awake and the agent driving it")
        let second = await open(one, "life-2")
        check(second != nil && folder()?.isClosed == true && second?.folderID == folder()?.id && second?.isHibernating == false,
              "a new agent tab opens in the hidden group, awake, without showing it")
        if let second, let page = try? await AgentBrowser.page(second.id) {
            let ready = try? await page.callAsync("return document.readyState") as? String
            check(ready == "complete" && second.url.contains("life-2"), "a page in the hidden group loads and answers the agent: \(ready ?? "nothing")")
        } else {
            check(false, "a page in the hidden group loads and answers the agent")
        }

        // A hidden group sleeps after its agent is done, but the group stays hidden for the next run.
        check(await send("DELETE", nil, session: one).status == 200, "DELETE /mcp ends the session")
        check(!activity.drives(first.id) && activity.tabs(of: AgentIdentity(client: "claude-code")).isEmpty, "the session ending releases the agent's tabs")
        check(folder()?.isClosed == true && folder()?.runsHidden == true, "a group the person hid stays hidden when its agents are done")
        check(!first.isHibernating, "its pages are still awake just after")
        await wait(2200)
        check(first.isHibernating && second?.isHibernating == true, "its pages sleep after the delay")

        // Done: the group fades out, awake, then its pages sleep. The next agent tab brings it back.
        state.reopenFolder(folder()?.id ?? "", selecting: false, expanding: true)
        check(folder()?.isClosed != true && folder()?.runsHidden == nil, "showing the group clears the hidden-on-purpose mark")
        guard let two = await connect(), let third = await open(two, "life-3") else { return check(false, "a second session opens a tab") }
        check(await send("DELETE", nil, session: two, token: nil).status == 401, "DELETE needs the token too")
        check(await send("DELETE", nil, session: "no-such-session").status == 404, "DELETE of an unknown session is refused")
        check(activity.drives(third.id), "a refused DELETE ends nothing")
        check(await send("DELETE", nil, session: two).status == 200, "DELETE with the token ends it")
        check(!activity.drives(third.id), "the agent's tab is released, not stopped by the person")
        check(activity.log.first?.text != "Stopped by you", "finishing isn't logged as the person stopping it")
        check(folder()?.isClosed == true && folder()?.runsHidden == nil, "an Agents group of agents that are done fades out")
        check(!third.isHibernating, "the faded group keeps its pages awake for a moment")
        await wait(2200)
        check(third.isHibernating, "then its pages sleep")
        guard let three = await connect(), let fourth = await open(three, "life-4") else { return check(false, "a third session opens a tab") }
        check(folder()?.isClosed != true && fourth.folderID == folder()?.id, "the next agent tab brings a faded group back")

        // Shown again before the pages sleep: they stay.
        check(await send("DELETE", nil, session: three).status == 200 && folder()?.isClosed == true, "a done agent's group fades out again")
        state.reopenFolder(folder()?.id ?? "", selecting: false, expanding: true)
        await wait(2200)
        check(!fourth.isHibernating && folder()?.isClosed != true, "a group the person showed again keeps its pages awake")

        // Two sessions of one agent: it is done when the last ends. The person looking at its tab keeps the group.
        guard let a = await connect(), let b = await connect(), let fifth = await open(a, "life-5") else { return check(false, "two sessions of one agent") }
        _ = await send("DELETE", nil, session: a)
        check(activity.drives(fifth.id), "another session of the same agent keeps it going")
        state.select(fifth.id)
        _ = await send("DELETE", nil, session: b)
        check(!activity.drives(fifth.id) && folder()?.isClosed != true, "the group stays while the person is looking at one of its tabs")
        state.select(state.tabs.first { $0.folderID != folder()?.id }?.id ?? fifth.id)

        // A long silence is done too, unless the person holds the agent.
        reset()
        guard let quiet = await connect(), let sixth = await open(quiet, "life-6") else { return check(false, "a quiet agent opens a tab") }
        activity.setPaused(sixth.id, true)
        await wait(3000)
        check(activity.drives(sixth.id) && !activity.isResting(sixth.id), "an agent the person paused isn't done, and its bar stays")
        activity.setPaused(sixth.id, false)
        await wait(3000)
        check(!activity.drives(sixth.id) && folder()?.isClosed == true, "an agent silent for a long time is done: its group fades out")
        await wait(2000)
        check(sixth.isHibernating, "and its pages sleep")
        let again = await open(quiet, "life-7")
        check(again != nil && folder()?.isClosed != true, "its next request starts a new run")

        // The done tool: the agent says it is finished and keeps its session; its next tool call starts a new run.
        guard let live = await connect(), let eighth = await open(live, "life-8") else { return check(false, "an agent opens a tab before saying it is done") }
        check(AgentTools.list.contains { $0["name"] as? String == "done" } && AgentTools.instructions.contains("call done"), "the done tool is offered and the instructions mention it")
        check(activity.drives(eighth.id) && folder()?.isClosed != true, "before done the agent drives its tab and the group shows")
        let said = await call(live, "done")
        check(said.contains("Done.") && said.contains("\"isError\":false"), "the done tool answers: \(said)")
        check(!activity.drives(eighth.id) && activity.log.first?.text == "Finished", "done releases the agent's tabs (finished, not stopped by you)")
        check(folder()?.isClosed == true && folder()?.runsHidden == nil, "done fades the Agents group out")
        check(state.tab(eighth.id) != nil && !eighth.isHibernating, "the tab stays open for the person")
        await ping(live)
        let ninth = await open(live, "life-9")
        check(ninth != nil && activity.drives(ninth?.id ?? "") && folder()?.isClosed != true && ninth?.folderID == folder()?.id,
              "a tool call after done works: the agent drives a new tab and the group is back")
        _ = await call(live, "done")
        await wait(2200)
        check(eighth.isHibernating && folder()?.isClosed == true, "after done the hidden group's pages sleep as usual")
        check(await send("DELETE", nil, session: live).status == 200, "the session was still there after done")
        reset()

        // Reusing idle tabs after done, auto-closing untouched tabs, keeping user-touched tabs, and honoring stop().
        let personTabID = state.activeTabID.flatMap { id in state.tab(id)?.folderID != folder()?.id ? id : nil }
            ?? state.spaceTabs.first { $0.folderID != folder()?.id && !$0.isUnloaded }?.id
            ?? state.newTab(url: "\(base)/?person", select: true)?.id
            ?? ""
        guard let reuser = await connect(),
              let touched = await open(reuser, "reuse-touched"),
              let untouched = await open(reuser, "reuse-untouched") else {
            return check(false, "agent opens two tabs for reuse & wind-down checks")
        }
        state.select(touched.id)
        if !personTabID.isEmpty && personTabID != touched.id { state.select(personTabID) }
        AgentWindDown.sleepAfter = .seconds(30)
        AgentWindDown.closeAfter = .milliseconds(600)
        _ = await call(reuser, "done")
        check(folder()?.isClosed == true, "done hides the Agents group right away when nothing is selected in it")
        let idleList = await call(reuser, "tabs")
        check(idleList.contains(AgentBrowser.alias(touched.id)) && idleList.contains("[agent, idle]"),
              "tabs lists remaining owned tabs as [agent, idle] after done")
        let reused = await call(reuser, "outline", ["tab": AgentBrowser.alias(touched.id)])
        check(!reused.contains("\"isError\":true") && activity.drives(touched.id) && folder()?.isClosed != true
              && (AgentPill.isShown(state: state, chrome: browser.chrome) || state.agentsGroupShowsAgents(activity)),
              "reusing an idle agent tab re-adopts it, shows the Agents group, and updates agent indicators")
        _ = await call(reuser, "done")
        check(folder()?.isClosed == true, "done again hides the Agents group")
        await wait(900)
        check(state.tab(untouched.id) == nil, "untouched agent tabs close automatically after closeAfter")
        check(state.tab(touched.id) != nil, "agent tabs the person selected/touched stay open")
        let reopenedViaNav = await call(reuser, "navigate", ["tab": AgentBrowser.alias(touched.id), "url": "\(base)/?reuse-again"])
        check(!reopenedViaNav.contains("\"isError\":true") && activity.drives(touched.id),
              "the kept tab can still be reused later via navigate")
        activity.stop(touched.id)
        let deniedAfterStop = await call(reuser, "outline", ["tab": AgentBrowser.alias(touched.id)])
        check(deniedAfterStop.contains("\"isError\":true"), "stopping a tab prevents silent re-adoption later")
        reset()

        // More sessions than the limit drop the oldest, never all of them.
        var sessions: [String] = []
        for _ in 0..<(AgentServer.sessionLimit + 2) { if let id = await connect() { sessions.append(id) } }
        check(sessions.count == AgentServer.sessionLimit + 2, "every agent connects")
        check(await send("DELETE", nil, session: sessions[0]).status == 404, "the oldest session was dropped past the limit")
        let newest = await send("DELETE", nil, session: sessions[sessions.count - 1]).status
        let middle = await send("DELETE", nil, session: sessions[sessions.count / 2]).status
        check(newest == 200 && middle == 200, "the others are still live")
        activity.stopAll()

        // Saved sessions: the new field is optional.
        let plain = Data(#"{"id":"f1","name":"Agents","spaceID":"00000000-0000-0000-0000-000000000001","isOpen":true,"isClosed":true,"role":"agents"}"#.utf8)
        let old = try? JSONDecoder().decode(TabFolder.self, from: plain)
        check(old?.runsHidden == nil && old?.isClosed == true, "a saved closed Agents group without the field reads back as closed the usual way")
        var tucked = TabFolder(name: "Agents", spaceID: state.activeSpaceID)
        tucked.isClosed = true
        tucked.runsHidden = true
        let round = (try? JSONEncoder().encode(tucked)).flatMap { try? JSONDecoder().decode(TabFolder.self, from: $0) }
        check(round?.runsHidden == true, "a hidden-on-purpose group survives saving")
    }
}
#endif
