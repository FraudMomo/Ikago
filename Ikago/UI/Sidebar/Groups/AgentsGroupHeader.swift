import SwiftUI

/// The Agents group's header pieces (`OutlineGroupHeader`): at the start, the marks of the agents driving its tabs (a
/// sparkle while none does, a badge pulses while its agent works); at the end, when shut, a short stack of its tabs'
/// icons with their count.
struct AgentsGroupGlyph: View {
    let members: [TabItem]
    let colors: Palette
    private var activity: AgentActivity { .shared }

    var body: some View {
        let agents = Array(Set(members.compactMap { activity.tabs[$0.id]?.agent })).sorted { $0.name < $1.name }
        Group {
            if agents.isEmpty {
                Image(systemName: "sparkles").font(.system(size: 13, weight: .medium)).foregroundStyle(colors.secondary)
            } else {
                HStack(spacing: -5) {
                    ForEach(Array(agents.prefix(3).enumerated()), id: \.element) { index, agent in
                        AgentBadge(agent: agent, working: members.contains { activity.tabs[$0.id].map { $0.agent == agent && $0.working && !$0.paused } == true }, size: 16).zIndex(Double(-index))
                    }
                }
            }
        }
        .frame(minWidth: 16, minHeight: 16)
        .accessibilityHidden(true)
    }
}

struct AgentsGroupAccessory: View {
    let members: [TabItem]
    let open: Bool
    let colors: Palette
    private var activity: AgentActivity { .shared }

    var body: some View {
        HStack(spacing: 7) {
            if !open, !members.isEmpty {
                HStack(spacing: -3) {
                    ForEach(Array(members.prefix(3).enumerated()), id: \.element.id) { index, tab in
                        FaviconView(pageURL: tab.url, iconURL: tab.faviconURL?.absoluteString, size: 12)
                            .padding(1.5).background(Circle().fill(colors.panel)).zIndex(Double(-index))
                    }
                }
                Text("\(members.count)").font(.system(size: 11.5, weight: .medium).monospacedDigit()).foregroundStyle(colors.secondary)
            }
        }
    }
}
