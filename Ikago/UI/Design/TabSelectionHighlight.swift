import SwiftUI

/// One selection treatment shared by regular, pinned and split tabs in both layouts: the old tab's highlight fades out
/// as the new one's fades in. Rows live in separate hosts (the outline's cells, the rail's tiles), so a fade is the one
/// motion that reads the same everywhere.
///
/// With Liquid Glass on the highlight is a quiet piece of glass instead of a flat fill: it picks up the window's color
/// behind it. Lifted drag images (`drawsPicture`) can't render glass offscreen and keep the fill.
struct TabSelectionHighlight<S: InsettableShape>: View {
    let shape: S
    let active: Bool
    let colors: Palette
    @Environment(\.drawsPicture) private var drawsPicture
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if active { highlight.transition(.opacity) }
        }
        .animation(.ikagoQuick, value: active)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var highlight: some View {
        if colors.glassTabs && !drawsPicture && !reduceTransparency {
            // Dark: regular glass, which lifts the surface without a rim; light: clear glass tinted white, a bright chip.
            Color.clear.glassEffect(colors.isDark ? .regular.tint(Color.white.opacity(0.07)) : .clear.tint(Color.white.opacity(0.55)), in: shape)
                .overlay {
                    if !colors.isDark {
                        // Keep the glass edge legible on a nearly white Space surface.
                        shape.strokeBorder(.black.opacity(0.10), lineWidth: 0.5)
                    }
                }
        } else {
            shape.fill(colors.selected)
        }
    }
}
