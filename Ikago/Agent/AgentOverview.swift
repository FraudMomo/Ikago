import Foundation

/// The agents driving tabs in one window and what they are doing, for the sidebar's pill and the floating chip
/// (`AgentPill`) and its list.
@MainActor
struct AgentOverview {
    struct Member: Identifiable {
        let agent: AgentIdentity
        /// Its tabs in this window, in tab order.
        let tabIDs: [String]
        let working: Bool
        let paused: Bool
        var id: AgentIdentity { agent }
    }

    let agents: [Member]
    /// Approvals waiting on tabs of this window.
    let needsYou: [AgentActivity.Approval]

    init(state: BrowserState, activity: AgentActivity) {
        let driven = state.tabs.filter { activity.tabs[$0.id] != nil }.map(\.id)
        let names = Set(driven.compactMap { activity.tabs[$0]?.agent })
        agents = names.sorted { $0.name < $1.name }.map { agent in
            let mine = driven.filter { activity.tabs[$0]?.agent == agent }
            let states = mine.compactMap { activity.tabs[$0] }
            return Member(agent: agent, tabIDs: mine, working: states.contains { $0.working && !$0.paused },
                          paused: !states.isEmpty && states.allSatisfy(\.paused))
        }
        needsYou = activity.approvals.filter { state.tab($0.tabID) != nil }
    }

    var isEmpty: Bool { agents.isEmpty }
    var tabCount: Int { agents.reduce(0) { $0 + $1.tabIDs.count } }
    var working: Bool { agents.contains(where: \.working) }

    /// "1 needs you", "Claude Code", "2 agents": who, short. Working or paused is the badge's to show.
    var title: String {
        if !needsYou.isEmpty { return "\(needsYou.count) needs you" }
        return agents.count == 1 ? agents[0].agent.name : "\(agents.count) agents"
    }

    /// Who is at work and what waits on the person: closing the card remembers it, and anything outside it (a new agent,
    /// a new approval) brings the card back.
    var signature: Set<String> { Set(agents.map { "agent:" + $0.agent.name } + needsYou.map { "ask:" + $0.id.uuidString }) }

    var tabsText: String { "\(tabCount) \(tabCount == 1 ? "tab" : "tabs")" }
}
