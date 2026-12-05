#if DEBUG
import AppKit
import Darwin

/// What an agent's open action costs Ikago while it pulses its badges: nothing per frame. The pulse is a Core Animation
/// animation (`AgentPulse`), run by the render server; as a SwiftUI `repeatForever` it drew the window's views again on
/// every frame, about a fifth of a core for as long as an agent had an action open (and WindowServer more). Between
/// requests, with every action ended, nothing pulses at all. Run with the fixture server's address, as `agentgroupchecks`.
@MainActor
enum AgentPulseChecks {
    static func run(_ c: BrowserWindowController, base: String) async {
        guard WebProfiles.isTestMode, let url = URL(string: base), url.host == "127.0.0.1", let port = url.port else { return }
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST agentpulse \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let state = c.state, activity = AgentActivity.shared
        let layout = (state.browserPreferences.sidebarTopTabs, state.browserPreferences.sidebarCompact, state.sidebarVisible)
        defer {
            activity.stopAll()
            for folder in state.spaceFolders where folder.role == .agents {
                for tab in state.tabs(inSubtree: folder) { state.closeTab(tab.id) }
                state.deleteFolder(folder.id)
            }
            (state.browserPreferences.sidebarTopTabs, state.browserPreferences.sidebarCompact, state.sidebarVisible) = layout
            print("IKTEST agentpulsechecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
        }
        state.browserPreferences.sidebarTopTabs = nil
        state.browserPreferences.sidebarCompact = nil
        state.sidebarVisible = true
        func pulses() -> (views: Int, running: Int) {
            func find(_ view: NSView) -> [AgentPulseView] { (view as? AgentPulseView).map { [$0] } ?? view.subviews.flatMap(find) }
            let found = c.window?.contentView.map(find) ?? []
            return (found.count, found.filter(\.isAnimating).count)
        }
        /// Ikago's own CPU, as a share of one core, over `seconds`.
        func load(over seconds: Double) async -> Double {
            let start = clock()
            try? await Task.sleep(for: .seconds(seconds))
            return Double(clock() - start) / Double(CLOCKS_PER_SEC) / seconds
        }
        let visible = c.window?.occlusionState.contains(.visible) == true

        // Two tabs driven, one with an action open (the demo opens one and ends the other).
        AgentActivity.restAfter = .seconds(600)
        defer { AgentActivity.restAfter = .seconds(20) }
        DemoSetup.agentTabs("2,claude-code,\(port)", c)
        try? await Task.sleep(for: .milliseconds(2500))
        let working = pulses()
        check(working.views > 0 && (!visible || working.running == working.views), "badges of the working tab pulse (\(working))")
        let busy = await load(over: 2)
        check(busy < 0.08, "with an action open Ikago stays idle: \(Int(busy * 100))% of a core")

        // Every action ended: the agent is between requests and nothing pulses.
        for id in Array(activity.tabs.keys) { activity.end(id) }
        try? await Task.sleep(for: .milliseconds(600))
        check(pulses().views == 0, "between requests no badge pulses (\(pulses()))")
        let idle = await load(over: 2)
        check(idle < 0.08, "and Ikago stays idle: \(Int(idle * 100))% of a core")
    }
}
#endif
