import SwiftUI

/// The Agents group's pieces, in the sidebar's header (`OutlineGroupHeader`) and the Top Tabs chip
/// (`TopBarGroupChip`): at the start, the marks of the agents driving its tabs (a sparkle while none does, a badge pulses
/// while its agent works); at the end, when shut, a short stack of its tabs' icons with their count.
struct AgentsGroupGlyph: View {
    let members: [TabItem]
    let colors: Palette
    /// The sparkle's color; the rainbow when unset.
    var ink: Color?
    private var activity: AgentActivity { .shared }

    static let markSize: CGFloat = 16
    private static let overlap: CGFloat = 5
    private static let shown = 3

    /// The agents driving these tabs, in the order their marks show.
    @MainActor static func agents(in members: [TabItem]) -> [AgentIdentity] {
        Array(Set(members.compactMap { AgentActivity.shared.tabs[$0.id]?.agent })).sorted { $0.name < $1.name }
    }

    /// Its width: one mark per agent (up to three, overlapping), or the sparkle.
    @MainActor static func width(of members: [TabItem]) -> CGFloat {
        markSize + CGFloat(max(0, min(agents(in: members).count, shown) - 1)) * (markSize - overlap)
    }

    var body: some View {
        let agents = Self.agents(in: members)
        Group {
            if agents.isEmpty {
                Image(systemName: "sparkles").font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ink.map(AnyShapeStyle.init) ?? AnyShapeStyle(AgentsGradient.linear))
            } else {
                HStack(spacing: -Self.overlap) {
                    ForEach(Array(agents.prefix(Self.shown).enumerated()), id: \.element) { index, agent in
                        AgentBadge(agent: agent, working: members.contains { activity.tabs[$0.id].map { $0.agent == agent && $0.working && !$0.paused } == true }, size: Self.markSize).zIndex(Double(-index))
                    }
                }
            }
        }
        .frame(minWidth: Self.markSize, minHeight: Self.markSize)
        .accessibilityHidden(true)
    }
}

struct AgentsGroupAccessory: View {
    let members: [TabItem]
    let open: Bool
    let colors: Palette
    /// In the Top Tabs chip: closer together, and the count in the chip's ink.
    var ink: Color?

    private static let icon: CGFloat = 12
    private static let ring: CGFloat = 1.5
    private static let overlap: CGFloat = 3
    private static let shown = 3
    private var spacing: CGFloat { ink == nil ? 7 : 4 }

    /// Its width for `count` tabs when the group is shut (zero when open or empty).
    static func width(count: Int, open: Bool, compact: Bool) -> CGFloat {
        guard !open, count > 0 else { return 0 }
        let step = icon + 2 * ring
        let stack = step + CGFloat(min(count, shown) - 1) * (step - overlap)
        return stack + (compact ? 4 : 7) + CGFloat(String(count).count) * 7
    }

    var body: some View {
        HStack(spacing: spacing) {
            if !open, !members.isEmpty {
                HStack(spacing: -Self.overlap) {
                    ForEach(Array(members.prefix(Self.shown).enumerated()), id: \.element.id) { index, tab in
                        FaviconView(pageURL: tab.url, iconURL: tab.faviconURL?.absoluteString, size: Self.icon)
                            .padding(Self.ring).background(Circle().fill(colors.panel)).zIndex(Double(-index))
                    }
                }
                Text("\(members.count)").font(.system(size: 11.5, weight: .medium).monospacedDigit()).foregroundStyle(ink ?? colors.secondary)
            }
        }
    }
}
