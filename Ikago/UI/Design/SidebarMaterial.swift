import AppKit
import SwiftUI

/// Native frosted sidebar material, independently selectable from Liquid Glass.
struct SidebarMaterialSurface<S: Shape>: ViewModifier {
    let shape: S
    let colors: Palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        content.background {
            if reduceTransparency {
                shape.fill(colors.panel)
            } else {
                SidebarVisualEffect(tint: colors.nsTint)
                    .overlay(shape.fill(colors.tint.opacity(0.22)))
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct SidebarVisualEffect: FillingViewRepresentable {
    let tint: NSColor
    var material: NSVisualEffectView.Material = .sidebar
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        let rgb = tint.usingColorSpace(.sRGB) ?? tint
        let dark = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent < 0.5
        view.appearance = NSAppearance(named: dark ? .vibrantDark : .vibrantLight)
    }
}

/// A frosted backing for something small that floats over the page (the icon sidebar's Magnify islands): the system's blur
/// with the Space's tint over it, never an outline. `amount` is how much frost there is, 0 (clear) to 1 (the most): what
/// lies behind is always blurred, and more amount only makes it milkier, so a row can be frosted in proportion to how much
/// it stands out without the page showing through sharp. A solid panel under Reduce Transparency.
struct FrostedBacking<S: Shape>: View {
    let shape: S
    let colors: Palette
    var amount: Double = 1
    /// Floating islands take `Palette.islandTint`, which is whiter over the standard light colors.
    var island = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            shape.fill(colors.panel).opacity(min(1, amount * 3))
        } else {
            // The blur arrives within the first third of the amount, so an island fading in is never see-through and sharp.
            let blur = min(1, amount * 3)
            ZStack {
                SidebarVisualEffect(tint: colors.nsTint, material: .popover)
                if island && colors.islandTint != colors.tint {
                    colors.islandTint.opacity(0.4 + 0.35 * amount)
                } else {
                    colors.tint.opacity(0.12 + 0.4 * amount)
                }
            }
            .clipShape(shape)
            .opacity(blur)
            .allowsHitTesting(false)
        }
    }
}
