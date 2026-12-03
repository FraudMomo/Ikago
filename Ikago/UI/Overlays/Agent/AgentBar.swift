import SwiftUI

/// The bar at the foot of a tab an agent drives: one capsule with who is driving, what it is doing, and Pause and Stop.
/// When it wants to do something consequential (buy, pay, send, post, delete), the capsule becomes a small card that
/// asks: Don't Allow, Allow on the site, or Allow Once.
struct AgentBar: View {
    let tabID: String
    let palette: Palette
    private var colors: Palette { palette.card }

    init(tabID: String, colors: Palette) {
        self.tabID = tabID
        self.palette = colors
    }
    private var activity: AgentActivity { .shared }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = activity.tabs[tabID]
        let approval = activity.approval(for: tabID)
        let agent = state?.agent ?? .unknown
        Group {
            if let approval { asking(approval, agent: agent) } else { working(state, agent: agent) }
        }
        .foregroundStyle(colors.text)
        .modalSurface(colors, radius: approval == nil ? 22 : ModalMetrics.radius)
        .frame(maxWidth: approval == nil ? 520 : 460)
        .animation(reduceMotion ? nil : .ikagoQuick, value: state)
        .animation(reduceMotion ? nil : .ikagoQuick, value: approval)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(agent.name) is driving this tab")
    }

    private func working(_ state: AgentActivity.TabState?, agent: AgentIdentity) -> some View {
        let paused = state?.paused == true
        let status = paused ? "Paused" : state?.status ?? "Waiting"
        return HStack(spacing: 10) {
            AgentBadge(agent: agent, working: state?.working == true && !paused, paused: paused, size: 22)
            Text("\(Text(agent.name).fontWeight(.semibold))  \(Text(status).foregroundStyle(colors.secondary))")
                .font(.system(size: 12.5)).lineLimit(1).truncationMode(.tail)
                .contentTransition(.opacity)
            Spacer(minLength: 4)
            AgentBarButton(symbol: paused ? "play.fill" : "pause.fill", help: paused ? "Let the agent continue here" : "Hold the agent here until you resume",
                           colors: colors) { activity.setPaused(tabID, !paused) }
            AgentBarButton(symbol: "stop.fill", help: "Take this tab back: the agent can't act here again", colors: colors) { activity.stop(tabID) }
        }
        .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 8)
    }

    private func asking(_ approval: AgentActivity.Approval, agent: AgentIdentity) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Circle().fill(colors.attention).frame(width: 8, height: 8).padding(.top, 5)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allow \(agent.name) to \(Self.lowercasingFirst(approval.action))?")
                        .font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    if !approval.site.isEmpty {
                        Text(approval.site).font(.system(size: 11.5)).foregroundStyle(colors.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Don’t Allow") { activity.answer(approval.id, .deny) }.buttonStyle(InkButtonStyle(colors: colors))
                if !approval.site.isEmpty {
                    Button("Allow on \(approval.site)") { activity.answer(approval.id, .site) }
                        .buttonStyle(InkButtonStyle(colors: colors)).frame(maxWidth: 170)
                        .help("Agents act on \(approval.site) without asking until you stop them or quit Ikago")
                }
                Button("Allow Once") { activity.answer(approval.id, .once) }.buttonStyle(InkButtonStyle(colors: colors, prominent: true))
            }
        }
        .padding(14)
        .transition(.opacity)
    }

    /// "Click “Buy now”" reads as "…to click “Buy now”?"; an action that starts with a name or an acronym keeps its capital.
    private static func lowercasingFirst(_ action: String) -> String {
        let letters = Array(action.prefix(2))
        guard letters.count == 2, letters[0].isUppercase, letters[1].isLowercase else { return action }
        return letters[0].lowercased() + action.dropFirst()
    }
}

/// Pause and Stop in the bar: a 24 pt circle with a faint fill (stronger on hover) and an icon in near-primary ink.
private struct AgentBarButton: View {
    let symbol: String
    let help: String
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(colors.text)
                .frame(width: 24, height: 24)
                .background(Circle().fill(colors.text.opacity(hovering ? 0.2 : 0.09)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}
