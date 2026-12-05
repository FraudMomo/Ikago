import SwiftUI

/// While agents drive tabs in this window: who, and how many tabs. One component in two places: a card in the sidebar's
/// footer, or (with the sidebar hidden, as icons, or in Top Tabs) a compact chip at the window's top right. A click
/// opens it in place into the agents and their tabs (`AgentList`). Close puts it away until a new agent starts or one
/// asks for something; the Agents group's menu brings it back.
struct AgentPill: View {
    let state: BrowserState
    let chrome: ChromeModel
    let palette: Palette
    /// The chip at the top right instead of the sidebar's card.
    var floating = false
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(state: BrowserState, chrome: ChromeModel, colors: Palette, floating: Bool = false) {
        self.state = state
        self.chrome = chrome
        self.palette = colors
        self.floating = floating
    }

    /// Agents drive tabs here and the person hasn't closed the card since the last new thing. Agents that rest give it
    /// up while the Agents group shows them (its header or chip); with the group hidden, the card is the only sign of
    /// them, so it stays.
    static func isShown(state: BrowserState, chrome: ChromeModel) -> Bool {
        let activity = AgentActivity.shared
        guard !state.isPrivate, activity.isDriving(in: state) else { return false }
        if !chrome.showsAgentList, activity.allResting(in: state), state.agentsGroupShowsAgents(activity) { return false }
        guard let dismissed = chrome.dismissedAgents else { return true }
        return !AgentOverview(state: state, activity: .shared).signature.isSubset(of: dismissed)
    }

    private var colors: Palette { floating ? palette.card : palette }
    private var expanded: Bool { chrome.showsAgentList }
    private var motion: Animation? { reduceMotion ? nil : .island }

    var body: some View {
        let overview = AgentOverview(state: state, activity: .shared)
        if !overview.isEmpty {
            VStack(spacing: 0) {
                Button { withAnimation(motion) { chrome.showsAgentList.toggle() } } label: { row(overview) }
                    .buttonStyle(.plain)
                    .help(expanded ? "Hide the agents' tabs" : "The tabs agents drive")
                    .accessibilityLabel("\(overview.title), \(overview.working ? "working" : "paused"), \(overview.tabsText)")
                    .accessibilityHint(expanded ? "Hides the list" : "Shows the agents and their tabs")
                if expanded {
                    AgentList(state: state, chrome: chrome, colors: colors)
                        .padding(.horizontal, 6).padding(.bottom, 6)
                        .transition(.opacity.combined(with: .offset(y: floating ? -6 : 6)))
                }
            }
            .frame(width: floating && expanded ? 300 : nil)
            .frame(maxWidth: floating ? nil : .infinity)
            .fixedSize(horizontal: floating && !expanded, vertical: false)
            .modifier(Surface(colors: colors, floating: floating, expanded: expanded, hovered: hovering && !expanded))
            .footerClose(hovering && !expanded, label: "Close") { close(overview) }
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .ikagoQuick, value: hovering)
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }

    private func close(_ overview: AgentOverview) {
        withAnimation(motion) {
            chrome.showsAgentList = false
            chrome.dismissedAgents = overview.signature
        }
    }

    @ViewBuilder private func row(_ overview: AgentOverview) -> some View {
        let waiting = !overview.needsYou.isEmpty
        HStack(spacing: 8) {
            HStack(spacing: -6) {
                ForEach(Array(overview.agents.prefix(3).enumerated()), id: \.element.id) { index, member in
                    AgentBadge(agent: member.agent, working: member.working, paused: member.paused, size: floating ? 20 : 22)
                        .zIndex(Double(-index))
                }
            }
            HStack(spacing: 6) {
                if waiting { Circle().fill(colors.attention).frame(width: 7, height: 7) }
                Text(overview.title).font(.system(size: 12.5, weight: .semibold)).fadeTruncated()
                    .foregroundStyle(waiting ? colors.attention : colors.text)
            }
            if !floating || expanded { Spacer(minLength: 4) }
            Text(overview.tabsText).font(.system(size: 11.5)).lineLimit(1).fixedSize().foregroundStyle(colors.secondary)
            Image(systemName: expanded == floating ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold))
                .foregroundStyle(colors.tertiary)
        }
        .padding(.leading, floating ? 6 : 9).padding(.trailing, 11)
        .frame(height: floating ? 32 : 46)
        .contentShape(Rectangle())
    }

    /// The sidebar's footer card, or the chip's card over the page.
    private struct Surface: ViewModifier {
        let colors: Palette
        let floating: Bool
        let expanded: Bool
        let hovered: Bool

        func body(content: Content) -> some View {
            if floating {
                content.background(RoundedRectangle(cornerRadius: ModalMetrics.radius, style: .continuous)
                    .fill(colors.text.opacity(hovered ? (colors.isDark ? 0.08 : 0.05) : 0)))
                    .modalSurface(colors)
            } else {
                content.footerCard(colors, expanded: expanded, hovered: hovered)
            }
        }
    }
}
