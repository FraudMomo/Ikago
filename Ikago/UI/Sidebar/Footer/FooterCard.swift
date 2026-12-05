import SwiftUI

extension View {
    /// A card in the sidebar's footer (the media player, the agents, an update): the sidebar controls' own glass, or a
    /// solid card in the page's color with glass off, a soft shadow and no outline. Every footer card takes it, so they
    /// stack as one family. Glass draws its own edge, so the light top edge of a solid dark card is for glass off only:
    /// on glass it read as a white outline. `hovered`: a card that answers a click lifts a little under the pointer
    /// (lighter in dark, darker in light), above the surface and under the content, so it reads as pressable.
    func footerCard(_ colors: Palette, expanded: Bool = false, hovered: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return background(shape.fill(colors.text.opacity(hovered ? (colors.isDark ? 0.08 : 0.05) : 0)))
            .background { if !colors.glass { shape.fill(colors.pageBackground) } }
            .glassControl(shape, colors, reacts: false)
            .softEdge(shape, colors, onGlass: colors.glass)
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
/// It darkens under the pointer and dips when pressed, like the cards' other buttons.
struct FooterCloseButton: View {
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(Style(hovering: hovering))
            .onHover { hovering = $0 }
            .animation(.ikagoQuick, value: hovering)
            .help(label).accessibilityLabel(label)
    }

    private struct Style: ButtonStyle {
        let hovering: Bool
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                .foregroundStyle(hovering ? .primary : .secondary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(.regularMaterial))
                .overlay(Circle().fill(.primary.opacity(pressed ? 0.16 : hovering ? 0.1 : 0)))
                .contentShape(Circle())
                .scaleEffect(pressed && !reduceMotion ? 0.92 : 1)
                .animation(.ikagoQuick, value: pressed)
        }
    }
}

/// The cards above the Space switcher, one family with the same width, surface and spacing: the media player, the
/// agents at work, a suggestion to open the site in WebKit, then an update (ready, downloading, installing, or just installed). Each can be closed; each comes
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
        let update = SidebarUpdatePill.isShown(in: chrome, appearsActive: appearsActive)
        let updated = !update && WhatsNew.shared.announces
        let suggestion = state.engineSuggestion
        VStack(spacing: 6) {
            SidebarMediaPlayer(state: state, commands: commands)
            if agents { AgentPill(state: state, chrome: chrome, colors: colors) }
            if let suggestion { EngineSuggestionCard(state: state, suggestion: suggestion, colors: colors, commands: commands) }
            if update { SidebarUpdatePill(chrome: chrome, colors: colors) }
            if updated { UpdatedPill(chrome: chrome, colors: colors) }
        }
        .animation(reduceMotion ? nil : .ikago, value: agents)
        .animation(reduceMotion ? nil : .ikago, value: suggestion)
        .animation(reduceMotion ? nil : .ikago, value: update)
        .animation(reduceMotion ? nil : .ikago, value: updated)
    }
}
