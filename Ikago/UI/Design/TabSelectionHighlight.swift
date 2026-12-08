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
            Color.clear.glassEffect(colors.isDark ? .regular.tint(Color.white.opacity(0.07)) : .clear.tint(Color.white.opacity(0.7)), in: shape)
                .background { if !colors.surfaceIsDark { lift } }
        } else {
            shape.fill(colors.selected)
                .background { if !colors.surfaceIsDark { lift } }
        }
    }

    /// On a light surface the selection sits a hair above it: a soft shadow under it rather than a rim around it, so it
    /// reads on a nearly white Space color and stays light.
    private var lift: some View {
        shape.fill(Color.white.opacity(0.6)).shadow(color: .black.opacity(drawsPicture ? 0 : 0.08), radius: 2, y: 1)
    }
}
