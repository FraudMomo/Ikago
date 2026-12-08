import Foundation

/// How far Liquid Glass reaches (Settings ▸ Appearance ▸ Liquid Glass). Each level adds to the one before it, in the order
/// of `allCases`; the raw values are what is saved, so a level added later takes the next number wherever it sits.
enum GlassLevel: Int, Codable, CaseIterable, Identifiable, Comparable {
    /// Solid surfaces.
    case off = 0
    /// The sidebar's tabs alone: pinned tiles, the pinned grid, open tabs.
    case tabs = 4
    /// Tabs, and buttons, the address field and the small capsules that float over the page.
    case controls = 1
    /// Controls, and the sidebar, the icon rail and the tab row, the window's own surface.
    case sidebar = 2
    /// Everything: cards, prompts and dropdowns too.
    case everywhere = 3

    var id: Int { rawValue }
    /// Its place on the slider, from 0.
    var step: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    /// The level at a place on the slider.
    init?(step: Int) {
        guard Self.allCases.indices.contains(step) else { return nil }
        self = Self.allCases[step]
    }

    var name: String {
        switch self {
        case .off: "Off"
        case .tabs: "Tabs"
        case .controls: "Controls"
        case .sidebar: "Sidebar"
        case .everywhere: "Everywhere"
        }
    }

    var summary: String {
        switch self {
        case .off: "Solid surfaces, no glass"
        case .tabs: "Glass on the sidebar's tabs only: pinned tabs and open tabs"
        case .controls: "Glass on tabs, buttons, the address field and small floating capsules"
        case .sidebar: "Glass on controls, and on the sidebar, the icon rail and the tab row"
        case .everywhere: "Glass on controls, the sidebar, cards, prompts and dropdowns"
        }
    }

    /// The sidebar's tabs (pinned tiles, the grid, the open tabs' selection) are glass.
    var glassesTabs: Bool { self >= .tabs }
    /// Buttons, fields and capsules are glass.
    var glassesControls: Bool { self >= .controls }
    /// The window's own surface and the sidebars that slide over the page are glass.
    var glassesSurface: Bool { self >= .sidebar }
    /// Cards, prompts and dropdowns are glass.
    var glassesCards: Bool { self == .everywhere }

    static func < (a: GlassLevel, b: GlassLevel) -> Bool { a.step < b.step }

    /// The level an older session meant: its Liquid Glass switch, and its "glass on the window's surface" preference
    /// (unset: on). Glass on controls and overlays with a solid window was the closest to Controls.
    init(legacyGlass: Bool, surface: Bool?) {
        self = !legacyGlass ? .off : surface == false ? .controls : .everywhere
    }

    /// A level from outside (a saved session, a test action's argument); one this build doesn't know is Everywhere.
    init(from decoder: Decoder) throws {
        self = GlassLevel(rawValue: try decoder.singleValueContainer().decode(Int.self)) ?? .everywhere
    }
}
