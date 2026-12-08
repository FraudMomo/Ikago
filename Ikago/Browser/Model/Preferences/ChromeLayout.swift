import Foundation

/// A control that can be placed in the sidebar (Settings ▸ Layout ▸ Buttons).
enum ChromeItem: String, Codable, CaseIterable, Identifiable {
    case sidebarToggle, back, forward, reload, newTab, spaces, newSpace, history, downloads, settings, bookmarks, notes
    case share, assistant, devices, siteInfo
    /// The Space's tab groups as a menu: hidden ones to show again, and the others to go to.
    case tabGroups
    /// The browser's everyday commands in one menu (`BrowserMenuButton`).
    case menu

    var id: String { rawValue }

    var name: String {
        switch self {
        case .sidebarToggle: "Sidebar"
        case .back: "Back"
        case .forward: "Forward"
        case .reload: "Reload"
        case .newTab: "New Tab"
        case .spaces: "Spaces"
        case .newSpace: "New Space"
        case .bookmarks: "Bookmarks"
        case .history: "History"
        case .downloads: "Downloads"
        case .settings: "Settings"
        case .notes: "Notes"
        case .assistant: "Page Assistant"
        case .share: "Share"
        case .devices: "Other Devices"
        case .siteInfo: "Site & Extensions"
        case .tabGroups: "Tab Groups"
        case .menu: "Menu"
        }
    }

    /// The `ikago://` page a control opens, which can be pinned as a tab ("Pin as Tab").
    var pinnablePage: InternalPage? {
        switch self {
        case .bookmarks: .bookmarks
        case .notes: .notes
        case .history: .history
        case .downloads: .downloads
        case .assistant: .assistant
        default: nil
        }
    }

    /// Controls whose popover or menu opens from the button itself, so they never move into a More menu.
    var anchorsPopover: Bool {
        switch self {
        case .spaces, .downloads, .devices, .siteInfo, .share, .tabGroups, .menu: true
        default: false
        }
    }

    var symbol: String {
        switch self {
        case .sidebarToggle: "sidebar.left"
        case .back: "chevron.left"
        case .forward: "chevron.right"
        case .reload: "arrow.clockwise"
        case .newTab: "plus"
        case .spaces: "square.stack"
        case .newSpace: "plus.square.on.square"
        case .bookmarks: "bookmark"
        case .history: "clock"
        case .downloads: "arrow.down.circle"
        case .settings: "gearshape"
        case .notes: "note.text"
        case .assistant: "sparkles"
        case .share: "square.and.arrow.up"
        case .devices: "iphone"
        case .tabGroups: "square.stack.3d.down.right"
        case .siteInfo: "puzzlepiece.extension"
        case .menu: "ellipsis"
        }
    }
}

/// The places items can go: the sidebar's top row (beside the traffic lights, or at its end) and its bottom row
/// (centred); the left and right of the Top Tabs toolbar; inside the address field, in every layout; beside the address
/// above the page; and the top and foot of the icons-only sidebar.
/// Each layout has its own places, so an item can sit in the sidebar and in the toolbar at once.
enum ChromeZone: String, Codable, CaseIterable {
    case sidebarTop, sidebarBottom
    /// The sidebar's top row, right after the traffic lights (`sidebarTop` is the row's end).
    case sidebarTopLeading
    /// Top Tabs: the toolbar's left and right, the address between them.
    case toolbarLeading, toolbarTrailing
    /// Top Tabs: the tab row's start, after the traffic lights, and its far end.
    case tabRowLeading, tabRowTrailing
    /// Inside the address field, after the address. Reload and Site & Extensions there show while the pointer is over
    /// it (and while a page loads, or when a site asks for something).
    case address
    /// The Sidebar layout's bar above the page: left and right of the address, outside it.
    case abovePageLeading, abovePageTrailing
    /// The icons-only sidebar: its foot, and its top under the traffic lights.
    case rail, railTop

    var allowed: [ChromeItem] { ChromeItem.allCases }
    var title: String {
        switch self {
        case .sidebarTopLeading: "Top row, left"
        case .sidebarTop: "Top row"
        case .sidebarBottom: "Bottom row"
        case .toolbarLeading: "Left"
        case .toolbarTrailing: "Right"
        case .tabRowLeading: "Tab row, start"
        case .tabRowTrailing: "Tab row, end"
        case .address: "In the address field"
        case .abovePageLeading: "Left of the address"
        case .abovePageTrailing: "Right of the address"
        case .rail: "Icons-only sidebar, bottom"
        case .railTop: "Icons-only sidebar, top"
        }
    }
    /// The places an item moves between: placing it in one takes it out of the others in its family only.
    var family: [ChromeZone] {
        switch self {
        case .sidebarTopLeading, .sidebarTop, .sidebarBottom: Self.sidebarRows
        case .toolbarLeading, .toolbarTrailing, .tabRowLeading, .tabRowTrailing: Self.toolbarRow
        case .address: [.address]
        case .abovePageLeading, .abovePageTrailing: Self.abovePage
        case .rail, .railTop: Self.railPlaces
        }
    }
    static let sidebarRows: [ChromeZone] = [.sidebarTopLeading, .sidebarTop, .sidebarBottom]
    static let abovePage: [ChromeZone] = [.abovePageLeading, .abovePageTrailing]
    static let railPlaces: [ChromeZone] = [.railTop, .rail]
    /// Every Top Tabs place outside the address field: an item sits in one of them.
    static let toolbarRow: [ChromeZone] = [.toolbarLeading, .toolbarTrailing, .tabRowLeading, .tabRowTrailing]
}

/// Which controls show where, in order. Anything not placed is hidden.
struct ChromeLayout: Codable, Equatable {
    var sidebarTopLeading: [ChromeItem] = []
    var sidebarTop: [ChromeItem] = [.sidebarToggle, .back, .forward, .reload]
    var sidebarBottom: [ChromeItem] = [.spaces, .newSpace]
    /// Top Tabs: the toolbar's two sides, the address between them.
    var toolbarLeading: [ChromeItem] = Self.navigation
    var toolbarTrailing: [ChromeItem] = []
    /// Top Tabs: the tab row's start (after the traffic lights) and its far end.
    var tabRowLeading: [ChromeItem] = []
    var tabRowTrailing: [ChromeItem] = []
    /// Inside the address field, in every layout.
    var address: [ChromeItem] = [.reload, .siteInfo]
    /// The Sidebar layout's bar above the page, outside the address field.
    var abovePageLeading: [ChromeItem] = []
    var abovePageTrailing: [ChromeItem] = []
    /// The controls at the foot of the icons-only sidebar.
    var rail: [ChromeItem] = [.sidebarToggle]
    /// The controls at the top of the icons-only sidebar, under the traffic lights.
    var railTop: [ChromeItem] = []
    var sidebarShowsAddress = true
    var sidebarShowsNewTab = true

    /// Controls the Top Tabs toolbar keeps left of the address when taken from an older sidebar layout.
    static let navigation: [ChromeItem] = [.sidebarToggle, .back, .forward, .reload]

    /// The page tools new profiles place in every layout, next to each other: in the sidebars with the address in the
    /// sidebar, beside the address with it in a bar. The Page Assistant shows once Page
    /// assistance is on.
    static let tools: [ChromeItem] = [.bookmarks, .notes, .assistant]

    /// The standard layout with the address in the sidebar: the sidebar button beside the traffic lights, Back, Forward
    /// and Reload at the row's end, Site & Extensions in the address field, the Spaces, the tools and Settings at the
    /// foot; the icons-only sidebar has the sidebar button on top and New Tab and the tools at its foot.
    static var addressInSidebar: ChromeLayout {
        var layout = ChromeLayout()
        layout.sidebarTopLeading = [.sidebarToggle]
        layout.sidebarTop = [.back, .forward, .reload]
        layout.sidebarBottom = [.spaces] + tools + [.settings]
        layout.address = [.siteInfo]
        layout.railTop = [.sidebarToggle]
        layout.rail = [.newTab] + tools
        return layout
    }

    /// The standard layout with the address in a bar of its own (above the page, or Top Tabs): New Tab beside the
    /// traffic lights and the sidebar button at the row's end; Back, Forward and Reload left of the address, and Site &
    /// Extensions and the tools right of it, so the sidebars (and Top Tabs' icon sidebar) don't repeat them.
    static var addressInBar: ChromeLayout {
        var layout = addressInSidebar
        layout.sidebarTopLeading = [.newTab]
        layout.sidebarTop = [.sidebarToggle]
        layout.sidebarBottom = [.spaces, .settings]
        layout.rail = [.newTab]
        layout.address = []
        layout.abovePageLeading = [.back, .forward, .reload]
        layout.abovePageTrailing = [.siteInfo] + tools
        layout.toolbarLeading = [.back, .forward, .reload]
        layout.toolbarTrailing = [.siteInfo] + tools
        return layout
    }

    init() {}

    /// Places older layouts had, each read once into the place nearest it: a row's left, centre and right into the row,
    /// the toolbar's places beside the address into its sides, and the bar above the page (and the address field's two
    /// switches) into the address field.
    private enum Retired: String, CodingKey {
        case topLeading, topCenter, bottomLeading, bottomTrailing, toolbarNearLeading, toolbarNearTrailing
        case pageBarLeading, pageBarTrailing, addressShowsReload, addressShowsSiteInfo
    }

    /// Saved layouts from before a field existed keep working; the retired Top Bar's zones are ignored.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let old = try decoder.container(keyedBy: Retired.self)
        let d = ChromeLayout()
        // Skip items this version no longer has, so one retired control can't fail the whole session.
        func items<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, _ key: Key) throws -> [ChromeItem]? {
            try container.decodeIfPresent([String].self, forKey: key)?.compactMap(ChromeItem.init(rawValue:))
        }
        func merged(_ lists: [ChromeItem]?...) -> [ChromeItem] {
            var seen = Set<ChromeItem>()
            return lists.flatMap { $0 ?? [] }.filter { seen.insert($0).inserted }
        }
        sidebarTopLeading = try items(c, .sidebarTopLeading) ?? d.sidebarTopLeading
        sidebarTop = try merged(items(old, .topLeading), items(old, .topCenter), items(c, .sidebarTop) ?? d.sidebarTop)
        sidebarBottom = try merged(items(old, .bottomLeading), items(c, .sidebarBottom) ?? d.sidebarBottom,
                                   items(old, .bottomTrailing))
        sidebarShowsAddress = try c.decodeIfPresent(Bool.self, forKey: .sidebarShowsAddress) ?? true
        sidebarShowsNewTab = try c.decodeIfPresent(Bool.self, forKey: .sidebarShowsNewTab) ?? true
        // Layouts from before the toolbar had its own places: it showed the sidebar's top row, navigation on the left.
        toolbarLeading = try merged(items(c, .toolbarLeading) ?? sidebarTop.filter(Self.navigation.contains),
                                    items(old, .toolbarNearLeading))
        toolbarTrailing = try merged(items(old, .toolbarNearTrailing),
                                     items(c, .toolbarTrailing) ?? sidebarTop.filter { !Self.navigation.contains($0) })
        if let placed = try items(c, .address) {
            address = placed
        } else {
            let reload = try old.decodeIfPresent(Bool.self, forKey: .addressShowsReload) ?? true
            let site = try old.decodeIfPresent(Bool.self, forKey: .addressShowsSiteInfo) ?? true
            address = try merged(reload ? [.reload] : [], site ? [.siteInfo] : [], items(old, .pageBarLeading),
                                 items(old, .pageBarTrailing))
        }
        tabRowLeading = try items(c, .tabRowLeading) ?? d.tabRowLeading
        tabRowTrailing = try items(c, .tabRowTrailing) ?? d.tabRowTrailing
        abovePageLeading = try items(c, .abovePageLeading) ?? d.abovePageLeading
        abovePageTrailing = try items(c, .abovePageTrailing) ?? d.abovePageTrailing
        rail = try items(c, .rail) ?? d.rail
        railTop = try items(c, .railTop) ?? d.railTop
    }

    subscript(zone: ChromeZone) -> [ChromeItem] {
        get {
            switch zone {
            case .sidebarTopLeading: sidebarTopLeading
            case .sidebarTop: sidebarTop
            case .sidebarBottom: sidebarBottom
            case .toolbarLeading: toolbarLeading
            case .toolbarTrailing: toolbarTrailing
            case .tabRowLeading: tabRowLeading
            case .tabRowTrailing: tabRowTrailing
            case .address: address
            case .abovePageLeading: abovePageLeading
            case .abovePageTrailing: abovePageTrailing
            case .rail: rail
            case .railTop: railTop
            }
        }
        set {
            switch zone {
            case .sidebarTopLeading: sidebarTopLeading = newValue
            case .sidebarTop: sidebarTop = newValue
            case .sidebarBottom: sidebarBottom = newValue
            case .toolbarLeading: toolbarLeading = newValue
            case .toolbarTrailing: toolbarTrailing = newValue
            case .tabRowLeading: tabRowLeading = newValue
            case .tabRowTrailing: tabRowTrailing = newValue
            case .address: address = newValue
            case .abovePageLeading: abovePageLeading = newValue
            case .abovePageTrailing: abovePageTrailing = newValue
            case .rail: rail = newValue
            case .railTop: railTop = newValue
            }
        }
    }

    /// Moves (or adds) `item` into `zone` before `target`, or at the end. An item appears at most once per family.
    mutating func place(_ item: ChromeItem, in zone: ChromeZone, before target: ChromeItem? = nil) {
        guard zone.allowed.contains(item), item != target else { return }
        for other in zone.family { self[other].removeAll { $0 == item } }
        var items = self[zone]
        let index = target.flatMap { items.firstIndex(of: $0) } ?? items.count
        items.insert(item, at: index)
        self[zone] = items
    }

    /// Takes `item` out of `zones` (every place by default).
    mutating func remove(_ item: ChromeItem, from zones: [ChromeZone] = ChromeZone.allCases) {
        for zone in zones { self[zone].removeAll { $0 == item } }
    }

    /// Adds a control both layouts should show (the sidebar's top row and the toolbar's right), where it is missing.
    mutating func add(_ item: ChromeItem) {
        if !contains(item, in: .sidebarTop) { place(item, in: .sidebarTop) }
        if !contains(item, in: .toolbarTrailing) { place(item, in: .toolbarTrailing) }
    }

    func contains(_ item: ChromeItem) -> Bool {
        ChromeZone.allCases.contains { self[$0].contains(item) }
    }

    /// Whether `item` is placed in `zone`'s family.
    func contains(_ item: ChromeItem, in zone: ChromeZone) -> Bool {
        zone.family.contains { self[$0].contains(item) }
    }

    /// Items that can still be added to `zones`.
    func available(in zones: [ChromeZone] = ChromeZone.sidebarRows) -> [ChromeItem] {
        let used = Set(zones.flatMap { self[$0] })
        return ChromeItem.allCases.filter { !used.contains($0) }
    }
}
