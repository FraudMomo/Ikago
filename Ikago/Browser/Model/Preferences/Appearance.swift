import Foundation

/// The group label treatment shared by sidebar and top bar. In the sidebar: Minimal, an indented folder list; Card, the
/// group and its tabs on one soft card of its color; Color pill, a tinted pill heading a tinted card.
enum GroupLabelStyle: String, CaseIterable, Identifiable {
    case minimal, card, colorPill
    var id: String { rawValue }
    var name: String {
        switch self {
        case .minimal: "Folders"
        case .card: "Card"
        case .colorPill: "Color pill"
        }
    }
}

/// Where Top Tabs shows tab groups: as chips in the tab row, or as tiles in the icon sidebar.
enum GroupPlacement: String, Codable, CaseIterable, Identifiable {
    case topBar, sidebar
    var id: String { rawValue }

    /// A saved placement this version no longer has (both) reads as the tab row, so it never fails the session.
    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .topBar
    }

    var name: String {
        switch self {
        case .topBar: "Tab Row"
        case .sidebar: "Sidebar"
        }
    }
}

/// Top Tabs, where groups sit among the tabs of the row. Anywhere: each group wherever it was dragged or made (a group made
/// from a tab takes its place, a dragged chip drops between any two tabs); Start and End put every group, with its tabs, at the
/// row's leading or trailing end and the ungrouped tabs between.
enum TabRowGroupOrder: String, Codable, CaseIterable, Identifiable {
    case anywhere, start, end
    var id: String { rawValue }

    /// A saved order this version doesn't know reads as Anywhere, so it never fails the session.
    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .anywhere
    }

    var name: String {
        switch self {
        case .anywhere: "Anywhere"
        case .start: "Start"
        case .end: "End"
        }
    }
}

/// The icon sidebar's response to the pointer (Settings ▸ Layout ▸ Sidebar).
enum RailHoverEffect: String, Codable, CaseIterable, Identifiable {
    /// Icons near the pointer grow in place like the Dock's, the one under it most; names show in help tags.
    case magnify
    /// Show Names: the rail itself widens over the page; every icon stays where it is, its name beside it on its own row.
    case widen
    /// Full Sidebar: the full sidebar opens over the page, laid out as when it is always shown, while the pointer is on
    /// the rail. (Saved as "expand", its name before Show Names came.)
    case expand
    var id: String { rawValue }
    var name: String {
        switch self {
        case .magnify: "Magnify"
        case .widen: "Show Names"
        case .expand: "Full Sidebar"
        }
    }
    /// A panel slides out over the page and stays while the pointer is in it (Show Names, Full Sidebar), rather than icons
    /// growing under the pointer.
    var slidesOut: Bool { self != .magnify }
}

/// The bar above the page in either layout. Keep the saved keys when changing a style's display name.
enum TabsAddressStyle: String, Codable, CaseIterable, Identifiable {
    case wide, title
    var id: String { rawValue }

    /// Retired styles, including Centered and Soft Edge, restore as Address Field.
    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .wide
    }
    var name: String {
        switch self {
        case .wide: "Address Field"
        case .title: "Site and Title"
        }
    }
    var summary: String {
        switch self {
        case .wide: "The whole address across the bar"
        case .title: "The site and page title, with the address on hover"
        }
    }
}

/// How you edit the address: in place or in a floating command bar.
enum AddressStyle: String, Codable, CaseIterable, Identifiable {
    case integrated, floating
    var id: String { rawValue }
    var name: String { self == .integrated ? "Integrated" : "Floating" }
}

/// What ⌘T opens.
enum NewTabMode: String, Codable, CaseIterable, Identifiable {
    /// Ikago Home (ikago://home): bookmarks and frequently visited pages as tiles.
    case home
    case commandBar, homepage, extensionPage
    var id: String { rawValue }
    var name: String {
        switch self {
        case .home: "Ikago Home"
        case .commandBar: "Command bar"
        case .homepage: "Homepage"
        case .extensionPage: "Extension page"
        }
    }
}

/// Follow macOS, or force light or dark.
enum ColorMode: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
}

/// A Space's window color, one for light mode and one for dark mode (0xRRGGBB).
struct SpaceColors: Codable, Equatable, Hashable {
    var light: UInt32
    var dark: UInt32

    static let standard = presets[0].colors

    struct Preset: Identifiable {
        let name: String
        let colors: SpaceColors
        var id: String { name }
    }

    /// Space identity pairs that tint the full sidebar and top bar. The first is the standard; new Spaces take the next unused.
    static let presets: [Preset] = [
        Preset(name: "Graphite", colors: SpaceColors(light: 0xE8E8EA, dark: 0x141416)),
        Preset(name: "Mist", colors: SpaceColors(light: 0xB9D9EB, dark: 0x204355)),
        Preset(name: "Sand", colors: SpaceColors(light: 0xEED4AD, dark: 0x51402A)),
        Preset(name: "Sage", colors: SpaceColors(light: 0xBFD8B9, dark: 0x294A37)),
        Preset(name: "Rose", colors: SpaceColors(light: 0xEABAC8, dark: 0x542F40)),
        Preset(name: "Lilac", colors: SpaceColors(light: 0xCEBFF0, dark: 0x40335F)),
        Preset(name: "Stone", colors: SpaceColors(light: 0xD9C8BA, dark: 0x4B3D35)),
    ]

    /// The first release's stronger presets (navy-ish in dark mode), mapped to the new ones.
    static func migrated(_ colors: SpaceColors) -> SpaceColors {
        let neutralPairs: [SpaceColors: String] = [
            SpaceColors(light: 0xDDE5E8, dark: 0x212528): "Mist", SpaceColors(light: 0xE9E3D8, dark: 0x262420): "Sand",
            SpaceColors(light: 0xDFE7DC, dark: 0x212522): "Sage", SpaceColors(light: 0xEEE0E2, dark: 0x272224): "Rose",
            SpaceColors(light: 0xE4E1EE, dark: 0x232229): "Lilac", SpaceColors(light: 0xE5E2DE, dark: 0x242321): "Stone",
            // Graphite's dark tone was the page's own gray, so the page card vanished against the sidebar.
            SpaceColors(light: 0xE8E8EA, dark: 0x1E1E20): "Graphite"
        ]
        if let name = neutralPairs[colors], let preset = presets.first(where: { $0.name == name }) { return preset.colors }
        let old: [UInt32: String] = [0x1F2A30: "Mist", 0x2B2620: "Sand", 0x2F2226: "Rose", 0x1F2A22: "Sage",
                                     0x25223A: "Lilac", 0x1A2533: "Mist", 0x33241B: "Stone", 0x1C1E21: "Graphite"]
        guard let name = old[colors.dark] else { return colors }
        return presets.first { $0.name == name }?.colors ?? colors
    }

    /// Legacy theme names from older sessions.
    static func legacy(_ name: String?) -> SpaceColors? {
        let map = ["mist": "Mist", "sand": "Sand", "rose": "Rose", "graphite": "Graphite"]
        guard let name, let preset = map[name] else { return nil }
        return presets.first { $0.name == preset }?.colors
    }
}
