import SwiftUI

extension EnvironmentValues {
    /// False when the user turned glass off in Settings ▸ Appearance.
    @Entry var usesGlass = true
    /// The palette of the page a section sits on, so its cards can use `.surface`.
    @Entry var pagePalette: Palette? = nil
    /// Inside a private window: favicons stay in memory.
    @Entry var privateBrowsing = false
    /// Inside a `GlassControlGroup`: the capsule is the glass, so a control adds none of its own.
    @Entry var inGlassGroup = false
}

extension View {
    /// Liquid Glass for every button below this view that doesn't choose its own style.
    /// One style that decides inside: an `if` here would rebuild everything below it when the setting
    /// changes, and placed this high in the tree it overflows the stack when a page inserts a button.
    func glassButtons(_ enabled: Bool) -> some View {
        environment(\.usesGlass, enabled).buttonStyle(IkagoButtonStyle())
    }

    /// A control's own Liquid Glass, which brightens under the pointer and flexes when pressed.
    /// `active: false` shows nothing, without changing the view's identity.
    func glassControl<S: Shape>(_ shape: S, _ colors: Palette, active: Bool = true, reacts: Bool = true) -> some View {
        modifier(GlassControl(shape: shape, colors: colors, active: active, reacts: reacts))
    }

    /// Every chrome control answers the pointer the same way: a control that is its own glass brightens by itself
    /// (`glassControl`); otherwise (glass off, or inside a glass group) a quiet fill comes up behind it. A menu's label
    /// passes `glass: false`: the glass under a menu never sees the pointer. Put it before `glassControl`, on the label,
    /// so the fill sits under the icon.
    func chromeHover<S: Shape>(_ shape: S, _ colors: Palette, glass: Bool = true, enabled: Bool = true) -> some View {
        modifier(ChromeHover(shape: shape, colors: colors, glass: glass, enabled: enabled))
    }
}

private struct ChromeHover<S: Shape>: ViewModifier {
    let shape: S
    let colors: Palette
    let glass: Bool
    let enabled: Bool
    @State private var hovering = false
    @Environment(\.inGlassGroup) private var inGroup

    func body(content: Content) -> some View {
        let ownGlass = glass && colors.glass && !inGroup
        content
            .background(shape.fill(hovering && enabled && !ownGlass ? colors.hover.opacity(1.6) : .clear))
            .onHover { hovering = $0 }
            .animation(.ikagoQuick, value: hovering)
    }
}

struct IkagoButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View { StyledButton(configuration: configuration) }
}

private struct StyledButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    @Environment(\.usesGlass) private var usesGlass

    @ViewBuilder var body: some View {
        if usesGlass { Button(configuration).buttonStyle(.glass) } else { Button(configuration).buttonStyle(.bordered) }
    }
}

private struct GlassControl<S: Shape>: ViewModifier {
    let shape: S
    let colors: Palette
    let active: Bool
    let reacts: Bool
    @Environment(\.inGlassGroup) private var inGroup

    // Inside a group no glass effect is attached at all: even an identity effect under the group's interactive glass
    // could come back as a separate circle of glass around each control after a hover or redraw. The environment value
    // is fixed for a given place in the tree, so this branch never swaps a control's identity.
    @ViewBuilder func body(content: Content) -> some View {
        if inGroup {
            content
        } else {
            content.glassEffect(active && colors.glass ? .regular.interactive(reacts) : .identity, in: shape)
        }
    }
}

/// Controls that belong together, on one capsule of Liquid Glass that reacts to the pointer, like
/// macOS's own toolbars. Separate pieces of glass in a container melt together with visible necks.
struct GlassControlGroup<Content: View>: View {
    let colors: Palette
    var height: CGFloat? = nil
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 4)
            .frame(height: height)
            .environment(\.inGlassGroup, true)
            .glassEffect(colors.glass ? .regular.interactive() : .identity, in: Capsule())
    }
}
