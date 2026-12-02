import SwiftUI

/// What the agent card opens into: each agent with the tabs it drives in this window (a click goes to the tab), Stop for
/// one agent on hover, and at the foot Show Agent Tabs (when the Agents group is closed or folded) and Stop All Agents.
struct AgentList: View {
    let state: BrowserState
    let chrome: ChromeModel
    let colors: Palette
    private var activity: AgentActivity { .shared }

    var body: some View {
        let overview = AgentOverview(state: state, activity: activity)
        let folder = state.agentsFolder
        let hidden = folder.map { $0.isClosed == true || !$0.isOpen } ?? false
        VStack(alignment: .leading, spacing: 2) {
            Rectangle().fill(colors.separator).frame(height: 0.5).padding(.horizontal, 4).padding(.bottom, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(overview.agents) { member in
                        AgentListSection(member: member, state: state, chrome: chrome, colors: colors)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 260)
            .fixedSize(horizontal: false, vertical: true)
            Rectangle().fill(colors.separator).frame(height: 0.5).padding(.horizontal, 4).padding(.vertical, 4)
            if hidden {
                FooterRow(title: "Show Agent Tabs", symbol: "sidebar.squares.left", colors: colors) {
                    withAnimation(.ikago) { state.showAgentsFolder() }
                    chrome.showsAgentList = false
                }
            }
            FooterRow(title: "Stop All Agents", symbol: "stop.circle", colors: colors) {
                activity.stopAll()
                chrome.showsAgentList = false
            }
        }
    }
}

/// One agent: its mark and name, Stop (shown on hover), and its tabs.
private struct AgentListSection: View {
    let member: AgentOverview.Member
    let state: BrowserState
    let chrome: ChromeModel
    let colors: Palette
    @State private var hovering = false
    private var activity: AgentActivity { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 8) {
                AgentBadge(agent: member.agent, working: member.working, paused: member.paused, size: 18)
                Text(member.agent.name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(colors.text).lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                // Its state at rest, Stop in its place under the pointer (and always for VoiceOver).
                ZStack(alignment: .trailing) {
                    Text(member.paused ? "Paused" : member.working ? "Working" : "Waiting").font(.system(size: 11.5)).foregroundStyle(colors.secondary)
                        .opacity(hovering ? 0 : 1).accessibilityHidden(true)
                    Button("Stop") { activity.stop(member.agent) }
                        .buttonStyle(InkButtonStyle(colors: colors, compact: true))
                        .opacity(hovering ? 1 : 0)
                        .help("Take the tabs back from \(member.agent.name)")
                        .accessibilityLabel("Stop \(member.agent.name)")
                }
                .fixedSize()
            }
            .padding(.horizontal, 6).frame(height: 28)
            ForEach(member.tabIDs, id: \.self) { id in
                if let tab = state.tab(id) { AgentTabRow(tab: tab, state: state, chrome: chrome, colors: colors) }
            }
        }
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
    }
}

private struct AgentTabRow: View {
    let tab: TabItem
    let state: BrowserState
    let chrome: ChromeModel
    let colors: Palette
    @State private var hovering = false
    private var activity: AgentActivity { .shared }

    var body: some View {
        let approval = activity.approval(for: tab.id)
        let tabState = activity.tabs[tab.id]
        let status = approval.map { "Waiting for you: \($0.action)" }
            ?? (tabState?.paused == true ? "Paused" : tabState?.status ?? "Waiting")
        Button {
            withAnimation(.ikago) { state.select(tab.id) }
            chrome.showsAgentList = false
        } label: {
            HStack(spacing: 8) {
                FaviconView(tab: tab).frame(width: 16, height: 16).padding(.leading, 1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tab.displayTitle).font(.system(size: 12.5)).foregroundStyle(colors.text).lineLimit(1)
                    Text(status).font(.system(size: 11)).lineLimit(1)
                        .foregroundStyle(approval == nil ? colors.secondary : colors.attention)
                }
                Spacer(minLength: 4)
                if approval != nil { Circle().fill(colors.attention).frame(width: 7, height: 7) }
            }
            .padding(.horizontal, 6).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(colors.hover.opacity(hovering ? 1.6 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .help(tab.displayTitle)
    }
}

/// An action row at the foot of an opened footer card.
struct FooterRow: View {
    let title: String
    let symbol: String
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 12)).frame(width: 18)
                Text(title).font(.system(size: 12.5))
                Spacer(minLength: 0)
            }
            .foregroundStyle(colors.text)
            .padding(.horizontal, 6).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(colors.hover.opacity(hovering ? 1.6 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
    }
}
