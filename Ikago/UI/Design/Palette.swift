import AppKit
import SwiftUI

/// Colors for the window chrome, derived from the active Space's color and light/dark mode.
/// Text, highlights and surfaces are neutral (white or ink at an opacity) so any Space color
/// works; the accent is macOS's own accent color.
/// Equatable so SwiftUI can skip re-rendering a row whose inputs (palette included) didn't change: the palette
/// is rebuilt on every parent render, and an opaque value made every row look changed.
struct Palette: Equatable {
    /// Light or dark mode: pages, cards and the window's own appearance follow it.
    let isDark: Bool
    /// The Space's color is dark, whatever the mode: a Space may be white in dark mode or black in light. The chrome on that
    /// color (its ink, and the frost or glass over it) follows this, so the chosen color wins over the mode.
    let surfaceIsDark: Bool
    /// How far Liquid Glass reaches (Settings ▸ Appearance); `glass` and `glassCards` are what a view asks.
    private(set) var glassLevel: GlassLevel
    let tint: Color
    let nsTint: NSColor
    /// Floating islands over the page (Magnify's): with the standard colors in light mode a whiter frost, so they stand
    /// off a white page; otherwise the Space's own color.
    let islandTint: Color
    /// Those islands in Liquid Glass: clear glass with the standard colors, a touch of the Space's own color otherwise.
    let islandGlassTint: Color?
    let text: Color
    let secondary: Color
    let tertiary: Color
    let hover: Color
    let selected: Color
    /// A resting tile without glass (the pinned grid): a soft lift off the Space's color, lighter than the selection.
    let tile: Color
    let separator: Color
    /// Flat stand-in for glass when glass is off.
    let panel: Color
    let accent: Color
    let nsAccent: NSColor
    /// Behind web pages before they paint.
    let pageBackground: Color
    /// Top Tabs' sheet: the active tab and the toolbar it grows into, one surface. Lighter than the strip of tabs on the
    /// window's surface: white over a light Space color, a dark one lifted toward white.
    let tabSheet: Color
    /// The 0.5 pt hairline along the page card's top edge and around the active tab. The sheet already differs from the
    /// strip, so the line only finishes the edge: quieter with Liquid Glass, whose own surface is softer.
    let ring: Color

    init(colors: SpaceColors, isDark: Bool, glass: GlassLevel = .everywhere) {
        self.isDark = isDark
        glassLevel = glass
        let controlsAreGlass = glass.glassesControls
        nsTint = NSColor(hex: isDark ? colors.dark : colors.light)
        tint = Color(nsColor: nsTint)
        islandTint = !isDark && colors == .standard ? .white : tint
        islandGlassTint = colors == .standard ? nil : tint.opacity(0.3)
        let rgb = nsTint.usingColorSpace(.sRGB) ?? nsTint
        let darkSurface = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent < 0.5
        surfaceIsDark = darkSurface
        let ink = darkSurface ? Color.white : Color.black
        text = ink.opacity(isDark ? 0.92 : 0.86)
        secondary = ink.opacity(isDark ? 0.55 : 0.5)
        tertiary = ink.opacity(isDark ? 0.3 : 0.26)
        hover = ink.opacity(isDark ? 0.06 : 0.045)
        selected = darkSurface ? Color.white.opacity(0.16) : Color.white.opacity(0.85)
        tile = darkSurface ? Color.white.opacity(0.07) : Color.white.opacity(0.45)
        separator = ink.opacity(isDark ? 0.09 : 0.07)
        panel = Color(nsColor: nsTint.blended(withFraction: 0.06, of: darkSurface ? .black : .white) ?? nsTint)
        nsAccent = .controlAccentColor
        accent = Color(nsColor: .controlAccentColor)
        pageBackground = isDark ? Color(hex: 0x1C1C1E) : .white
        // By the Space's color, like the ink on it: a dark Space in light mode gets a dark sheet, never white under white ink.
        tabSheet = darkSurface ? Color(nsColor: nsTint.blended(withFraction: controlsAreGlass ? 0.15 : 0.09, of: .white) ?? nsTint) : .white
        ring = (darkSurface ? Color.white : Color.black).opacity(darkSurface ? (controlsAreGlass ? 0.07 : 0.09) : (controlsAreGlass ? 0.09 : 0.12))
    }
}

extension Palette {
    /// Controls, capsules and the small things that float over the page are Liquid Glass; off, they are flat panels.
    var glass: Bool { glassLevel.glassesControls }
    /// Cards, prompts and dropdowns are Liquid Glass; below Everywhere they are opaque.
    var glassCards: Bool { glassLevel.glassesCards }
    /// The sidebar's tabs are Liquid Glass (from the Tabs level up).
    var glassTabs: Bool { glassLevel.glassesTabs }
    /// This palette for drawing the sidebar's tabs: at the Tabs level their glass is on, as controls' is from Controls up,
    /// so a tab asks `glass` (and `glassControl`) the same way at every level.
    var forTabs: Palette {
        guard glassLevel == .tabs else { return self }
        var palette = self
        palette.glassLevel = .controls
        return palette
    }

    /// The same palette drawn over a page-colored bar: ink flips to whatever reads on `bar`. Over a photo (`onPhoto`) the
    /// quieter inks are brighter: the picture shows through them.
    init(_ base: Palette, over bar: NSColor, panelIsSurface: Bool = false, onPhoto: Bool = false) {
        let c = bar.usingColorSpace(.sRGB) ?? bar
        let luminance = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
        let dark = luminance < 0.5
        let ink = dark ? Color.white : Color.black
        isDark = dark
        surfaceIsDark = dark
        glassLevel = base.glassLevel
        nsTint = c
        tint = Color(nsColor: c)
        islandTint = base.islandTint
        islandGlassTint = base.islandGlassTint
        text = ink.opacity(dark ? 0.92 : 0.86)
        secondary = ink.opacity(onPhoto ? 0.78 : dark ? 0.6 : 0.55)
        tertiary = ink.opacity(onPhoto ? 0.6 : dark ? 0.32 : 0.28)
        hover = ink.opacity(dark ? 0.1 : 0.07)
        selected = dark ? Color.white.opacity(0.16) : Color.white.opacity(0.55)
        tile = dark ? Color.white.opacity(0.08) : Color.white.opacity(0.4)
        separator = ink.opacity(dark ? 0.12 : 0.1)
        panel = Color(nsColor: panelIsSurface ? c : c.blended(withFraction: 0.12, of: dark ? .white : .black) ?? c)
        accent = base.accent
        nsAccent = base.nsAccent
        pageBackground = base.pageBackground
        tabSheet = base.tabSheet
        ring = base.ring
    }
}

extension View {
    /// A floating surface: Liquid Glass, or a flat panel when glass is turned off.
    @ViewBuilder
    func surface<S: Shape>(_ shape: S, _ colors: Palette, translucentSidebar: Bool = false, tintOpacity: Double = 0.4) -> some View {
        if translucentSidebar {
            modifier(SidebarMaterialSurface(shape: shape, colors: colors))
        } else if colors.glass {
            glassEffect(.regular.tint(colors.tint.opacity(tintOpacity)), in: shape)
        } else {
            background(shape.fill(colors.panel))
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }

    /// 0xRRGGBB for storing a color picked in a ColorPicker.
    var hexValue: UInt32 {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .gray
        return UInt32(ns.redComponent * 255) << 16 | UInt32(ns.greenComponent * 255) << 8 | UInt32(ns.blueComponent * 255)
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }
}

/// Shared motion: one spring for everything that moves, so the app feels consistent. Short
/// (about 125–200 ms): chrome answers at once and never makes the person wait for it.
extension Animation {
    static let ikago = Animation.spring(duration: 0.16, bounce: 0)
    static let ikagoQuick = Animation.spring(duration: 0.1, bounce: 0)
    /// A sidebar group opening or closing: long enough to follow the rows below as they move.
    static let groupDisclosure = Animation.smooth(duration: groupDisclosureDuration)
    /// The sidebar list scrolls along with a closing group on this same spring (`ListScrollView.follow`).
    static let groupDisclosureDuration = 0.2
}
