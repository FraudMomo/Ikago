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
                if let ink {
                    Image(systemName: "sparkles").font(.system(size: 13, weight: .medium)).foregroundStyle(ink)
                } else {
                    Image(systemName: "sparkles").font(.system(size: 13, weight: .medium)).rainbowInk()
                }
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

/// The Agents group's look, in the sidebar's header and the Top Tabs chip: a solid shape (deep black in dark mode, white
/// in light, its text plain on it). While an agent is using the group (`AgentActivity.isUsing`) the rainbow glows from
/// behind it (`AgentsGlow`: a soft blur that reaches `reach` points past the shape's edge, fades in and out slowly and
/// flows, `RainbowFlow`) and the shape's own edge feathers into the glow, so the black or white melts into the colors with
/// no hard line. Idle, the glow view is gone, so nothing animates and nothing costs, the edge is crisp again, and the
/// shape grows into the room the glow took: the size of any other group's pill.
enum AgentsLook {
    /// How far the glow reaches past the shape's edge.
    static let reach: CGFloat = 4
    /// How soft the shape's edge is while the glow shows (the blur's radius).
    static let feather: CGFloat = 3

    /// The shape's fill and the ink on it.
    static func fill(_ colors: Palette) -> Color { colors.isDark ? .black : .white }
    static func ink(_ colors: Palette) -> Color { colors.isDark ? .white : .black }
}

/// The Agents group's shape: put it behind the header or chip. With `insets` (the sidebar's header, whose row has no
/// room around it) it keeps `reach` of room inside the row while the glow shows, and fills the row when idle.
struct AgentsBackdrop: View {
    let colors: Palette
    var radius: CGFloat
    /// An agent is using the group: the glow shows.
    let active: Bool
    var insets = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Inset for the glow, it stays concentric with the room it sits in.
        let inset = insets && active ? AgentsLook.reach : 0
        let shape = RoundedRectangle(cornerRadius: max(radius - inset, 0), style: .continuous)
        let soft = active ? AgentsLook.feather : 0
        shape.fill(AgentsLook.fill(colors))
            // The edge fades into the glow: the fill seen through its own blurred, slightly smaller shape.
            .mask { shape.inset(by: soft * 0.7).fill(.black).blur(radius: soft * 0.8) }
            .background {
                if active {
                    AgentsGlow(colors: colors, radius: max(radius - inset, 0))
                        .transition(.opacity)
                }
            }
            .padding(inset)
            .animation(reduceMotion ? nil : .ikago, value: active)
    }
}

/// The rainbow glowing from behind the Agents shape: seen through the blurred shape, on a view larger than it to hold
/// the blur. It takes no room.
struct AgentsGlow: View {
    let colors: Palette
    var radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let reach = AgentsLook.reach, room = reach * 2
        GeometryReader { box in
            RainbowFlow(breathes: true)
                .frame(width: box.size.width + 2 * room, height: box.size.height + 2 * room)
                .mask { shape.fill(.black).padding(room - reach / 2).blur(radius: reach * 0.75) }
                .offset(x: -room, y: -room)
        }
        .opacity(colors.isDark ? 1 : 0.8)
        .allowsHitTesting(false)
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
