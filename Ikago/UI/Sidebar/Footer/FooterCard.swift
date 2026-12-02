import SwiftUI

extension View {
    /// A card in the sidebar's footer (the media player, the agents, an update): the sidebar controls' own glass, or a
    /// solid card in the page's color with glass off, a soft shadow and no outline. Every footer card takes it, so they
    /// stack as one family.
    func footerCard(_ colors: Palette, expanded: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: expanded ? Radius.sheet : Radius.card, style: .continuous)
        return background { if !colors.glass { shape.fill(colors.pageBackground) } }
            .glassControl(shape, colors, reacts: false)
            .softEdge(shape, colors)
            .background(CardShadow(shape: shape, color: .black.opacity(colors.isDark ? 0.22 : 0.07), radius: expanded ? 12 : 5, y: expanded ? 4 : 1.5))
    }

    /// Close at a footer card's top right corner, shown while the pointer is over the card.
    func footerClose(_ visible: Bool, label: String, action: @escaping () -> Void) -> some View {
        overlay(alignment: .topTrailing) {
            FooterCloseButton(label: label, action: action)
                .offset(x: 7, y: -7)
                .opacity(visible ? 1 : 0)
                .allowsHitTesting(visible)
        }
    }
}

/// The small round Close on a footer card's corner (the media player's, too).
struct FooterCloseButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(.regularMaterial))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label).accessibilityLabel(label)
    }
}

/// The cards above the Space switcher, one family with the same width, surface and spacing: the media player, the
/// agents at work, then an update (ready, downloading, installing, or just installed). Each can be closed; each comes
/// back when it has something new to say (new playback, a new agent or approval, the next update check).
struct SidebarFooter: View {
    let state: BrowserState
    let chrome: ChromeModel
    let colors: Palette
    weak var commands: BrowserCommands?
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let agents = AgentPill.isShown(state: state, chrome: chrome)
        let update = SidebarUpdatePill.isShown(appearsActive: appearsActive)
        let updated = !update && WhatsNew.shared.announces
        VStack(spacing: 6) {
            SidebarMediaPlayer(state: state, commands: commands)
            if agents { AgentPill(state: state, chrome: chrome, colors: colors) }
            if update { SidebarUpdatePill(chrome: chrome, colors: colors) }
            if updated { UpdatedPill(chrome: chrome, colors: colors) }
        }
        .animation(reduceMotion ? nil : .ikago, value: agents)
        .animation(reduceMotion ? nil : .ikago, value: update)
        .animation(reduceMotion ? nil : .ikago, value: updated)
    }
}
