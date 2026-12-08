import AppKit
import SwiftUI

/// Full Sidebar and Show Names are hosted in the key browser window, where native Liquid Glass renders active.
struct RailWideLayers: View {
    let state: BrowserState
    let chrome: ChromeModel
    let palette: CommandPaletteModel
    weak var commands: BrowserCommands?

    var body: some View {
        GeometryReader { geometry in
            switch chrome.rail.effect {
            case .expand:
                RailExpandPanel(state: state, chrome: chrome, palette: palette, size: geometry.size, commands: commands)
            case .widen:
                RailWidenPanel(state: state, chrome: chrome, size: geometry.size, commands: commands)
            case .magnify, nil: EmptyView()
            }
        }
        .allowsHitTesting(chrome.rail.expanded)
    }
}

/// Magnify paints separate islands. Its child window keeps the page from receiving their pointer events.
struct RailMagnifyLayers: View {
    let state: BrowserState
    let chrome: ChromeModel
    weak var commands: BrowserCommands?

    var body: some View {
        GeometryReader { geometry in
            if chrome.rail.effect == .magnify {
                ZStack {
                    RailMagnifyLayer(state: state, chrome: chrome, size: geometry.size, commands: commands)
                    RailButtonLabel(state: state, model: chrome.rail)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: state.isFullScreen ? 0 : Radius.window, style: .continuous))
        .environment(\.colorScheme, state.isDark ? .dark : .light)
    }
}

/// Window coordinates (from the bottom) to the overlay's (from the top).
private func flipped(_ rect: CGRect, in size: CGSize) -> CGRect {
    CGRect(x: rect.minX, y: size.height - rect.maxY, width: rect.width, height: rect.height)
}

// MARK: - Expand

/// Expand: the full sidebar (`SidebarView`) opens over the rail and the page while the pointer is on it, laid out as
/// when it is always shown: the same top row, address field, essentials, groups and bottom bar, and the same drags
/// (reorder, into groups, out to split the page). It sits on the rail's frame from when it opened (`anchor`) and is the
/// sidebar's own width when out (`RailHoverModel.expandWidth`). AppKit keeps the traffic lights above the sidebar.
private struct RailExpandPanel: View {
    let state: BrowserState
    let chrome: ChromeModel
    let palette: CommandPaletteModel
    let size: CGSize
    weak var commands: BrowserCommands?

    var body: some View {
        let model = chrome.rail
        let out = model.expanded
        if let anchor = model.anchor {
            let rail = flipped(anchor, in: size)
            let full = model.expandWidth()
            // The full sidebar comes out whole, sliding in from the window's edge as a hidden sidebar does, never
            // growing out of the rail.
            ZStack(alignment: .leading) {
                RailExpandBackdrop(state: state, raised: out)
                SidebarView(state: state, chrome: chrome, palette: palette, commands: commands)
                    .environment(\.sidebarOverRail, true)
            }
            .frame(width: full, height: rail.height)
            .contentShape(Rectangle())
            .opacity(out ? 1 : 0)
            .offset(x: out ? 0 : -RailHover.slide)
            .animation(out ? RailHover.reveal : RailHover.conceal, value: out)
            .frame(width: full, height: rail.height, alignment: .leading)
            .opacity(model.shown ? 1 : 0)
            .animation(nil, value: model.shown)
            .allowsHitTesting(out)
            .position(x: rail.minX + full / 2, y: rail.midY)
            .frame(width: size.width, height: size.height)
        }
    }
}

/// The backdrop of Full Sidebar and Show Names carries the docked sidebar's material over the page.
private struct RailExpandBackdrop: View {
    let state: BrowserState
    let raised: Bool
    var named = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let colors = state.palette
        let glass = state.windowIsGlass && !reduceTransparency
        let shape = RoundedRectangle(cornerRadius: glass ? Radius.card + 4 : Radius.card, style: .continuous)
        ZStack {
            if state.frostedChrome {
                // Both sidebars use the same frosted material as the docked sidebar.
                SidebarVisualEffect(tint: colors.nsTint)
                    .overlay(colors.tint.opacity(WindowBackgroundView.frostTint))
            } else if glass {
                // Match the glass over the Space color in the docked sidebar.
                colors.tint
                Color.clear.surface(shape, colors).environment(\.colorScheme, colors.surfaceIsDark ? .dark : .light)
            } else {
                colors.tint
            }
        }
        .clipShape(shape)
        .background {
            if raised {
                CardShadow(shape: shape, color: .black.opacity(named ? 0.09 : colors.isDark ? 0.4 : 0.16),
                           radius: named ? 9 : 14, x: 2)
            }
        }
        .overlay {
            if !named { Color.clear.softEdge(shape, colors).allowsHitTesting(false) }
        }
    }
}

// MARK: - Magnify

/// Magnify: a copy of the rail's items over the rail (whose own items step aside, `covered`), with the icons near the
/// pointer growing, and beneath them a row under the tile at the pointer that reaches out over the page with its name.
/// The row is only a backdrop and a name: the icon on it is the copy's own, so there is one icon per tab and the row and
/// the icons move together in one window. The row glides from tile to tile; a click on its name works like the tile.
private struct RailMagnifyLayer: View {
    let state: BrowserState
    let chrome: ChromeModel
    let size: CGSize
    weak var commands: BrowserCommands?

    var body: some View {
        let model = chrome.rail
        if let anchor = model.anchor {
            let rail = flipped(anchor, in: size)
            ZStack(alignment: .topLeading) {
                RailMagnifyRow(state: state, model: model, size: size, commands: commands)
                SidebarRail(state: state, chrome: chrome, commands: commands, magnified: true)
                    .frame(width: rail.width, height: rail.height)
                    .position(x: rail.midX, y: rail.midY)
            }
            .frame(width: size.width, height: size.height)
            .opacity(model.shown ? 1 : 0)
            .animation(nil, value: model.shown)
            .allowsHitTesting(model.shown)
        }
    }
}

/// The carousel's islands, like the Dock's icons: each stays on its own tile and only changes size. Under the pointer's
/// tile a full island with the item's name; under the tiles just above and below it shorter, quieter ones. Every island is
/// frosted, in proportion to how much its icon is grown: the most for the item under the pointer. Moving to the next tile
/// the islands reach out and draw back on one spring, one that stops being a neighbour fades and a new one fades in;
/// nothing slides, so islands and icons never part. All of them fade in with Magnify itself (`strength`) and back out.
private struct RailMagnifyRow: View {
    let state: BrowserState
    let model: RailHoverModel
    let size: CGSize
    weak var commands: BrowserCommands?

    var body: some View {
        // Room for the longest island; each is as wide as it shows.
        let box: CGFloat = 340
        if let center = model.hovered {
            let rows = model.neighbours.map { ($0, false) } + [(center, true)]
            ZStack {
                ForEach(rows, id: \.0.key) { item, main in
                    let tile = flipped(item.tile, in: size)
                    RailRowContent(state: state, model: model, item: item, main: main, commands: commands) { width in
                        if main, abs(model.rowWidth - width) > 0.5 { model.rowWidth = width }
                    }
                    .frame(width: box, height: tile.height, alignment: .leading)
                    // Only its size and fade animate: an island sits on its tile, which moves only when the list scrolls,
                    // and then it moves with it, never after it.
                    // Only its size and fade animate: an island sits on its tile, which moves only when the list scrolls,
                    // and then it moves with it, never after it.
                    .animation(nil) { $0.position(x: tile.minX + box / 2, y: tile.midY) }
                    .zIndex(main ? 1 : 0)
                    .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(model.shown)
        }
    }
}

/// Magnify over one of the rail's own buttons: its name on an island just past the rail, level with it, as the tiles
/// show theirs. Only a label: the pointer goes through the overlay to the button (`RailHoverModel.buttonLabel`).
private struct RailButtonLabel: View {
    let state: BrowserState
    let model: RailHoverModel

    var body: some View {
        let colors = state.palette
        let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
        ZStack(alignment: .topLeading) {
            if let label = model.buttonLabel, let rail = model.surface?.windowRect {
                Text(label.text).font(.system(size: RailHover.nameSize, weight: .medium)).foregroundStyle(colors.text)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background { IslandBacking(shape: shape, colors: colors, scale: 1) }
                    .fixedSize()
                    // Just past the rail, the label's middle level with the button's.
                    .offset(x: rail.maxX + 6, y: label.frame.midY - 15)
                    .id(label.text)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.ikagoQuick, value: model.buttonLabel?.text)
        .allowsHitTesting(false)
    }
}

/// A Magnify island's backing. Liquid Glass while glass is on, as the app's other floating surfaces (clear with the
/// standard colors, `Palette.islandGlassTint`); else frosted, with a hairline and a soft shadow on the island under the
/// pointer (`lifted`) so it stands off a white page. The tab on screen has an accent wash in every color and material.
private struct IslandBacking: View {
    let shape: RoundedRectangle
    let colors: Palette
    /// The icon's growth there, which sets the shadow's reach.
    let scale: CGFloat
    /// How much the island shows: all of it under the pointer, less for a neighbour, none as Magnify fades.
    var amount: Double = 1
    var lifted = true
    /// The active tab's island: an accent wash, fading with the frost (fading with Magnify's strength instead, it was
    /// still there when the islands handed back to the rail, and the hand-off popped).
    var active = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if colors.glass && !reduceTransparency {
                Color.clear.glassEffect(colors.islandGlassTint.map { .regular.tint($0) } ?? .regular, in: shape)
                    .opacity(min(1, amount * 3))
            } else {
                IslandShadow(shape: shape, color: .black.opacity((colors.isDark ? 0.3 : 0.12) * amount * (lifted ? 1 : 0.5)),
                             radius: 6 + 8 * scale)
                FrostedBacking(shape: shape, colors: colors, amount: amount, island: true)
                shape.strokeBorder(colors.ring.opacity(lifted ? amount : amount * 0.5), lineWidth: 0.5)
            }
            if active {
                shape.fill(colors.accent.opacity((colors.isDark ? 0.26 : 0.14) * amount))
                shape.strokeBorder(colors.accent.opacity(0.4 * amount), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// An island's shadow: cast from a shape a point inside its outline and cut out under the island, so the frost stays clear
/// and nothing shows around its edge (`CardShadow` cuts a point past the outline, which leaves a bright line between a
/// frosted island and its shadow).
private struct IslandShadow: View {
    let shape: RoundedRectangle
    let color: Color
    let radius: CGFloat

    var body: some View {
        shape.inset(by: 1).fill(.black)
            .shadow(color: color, radius: radius, y: 3)
            .overlay { shape.fill(.black).compositingGroup().blendMode(.destinationOut) }
            .compositingGroup()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// One island: room for the tile's icon (drawn by the rail's copy above it) and the item's name, on a frosted backing; the
/// hovered tab's island also has its controls (sound, close). The name is laid out at the size its place in the carousel
/// gives it (the icon's growth), never scaled, and the island is as tall as the grown icon plus the same room all round.
/// It is laid out at its full length always and shown to `width`: the hovered island shows all of it, a neighbour at most
/// `neighbourWidth`, its name fading where it is cut.
private struct RailRowContent: View {
    let state: BrowserState
    let model: RailHoverModel
    let item: RailHoveredItem
    let main: Bool
    weak var commands: BrowserCommands?
    /// Reports the width the island shows.
    let shows: (CGFloat) -> Void
    @State private var natural: CGFloat = 0

    static let neighbourWidth: CGFloat = 132

    var body: some View {
        let colors = state.palette
        let scale = RailHover.scale(main ? .hovered : .neighbour, strength: model.strength)
        let height = RailHover.islandHeight(iconSize: item.iconSize, scale: scale)
        let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
        let frost = RailHover.frost(scale: scale) * model.strength
        let width = natural == 0 ? nil : main ? natural : min(natural, Self.neighbourWidth)
        let cut = !main && natural > Self.neighbourWidth
        let tab = main ? tabItem : nil
        HStack(spacing: 4) {
            Button(action: activate) {
                HStack(spacing: 4) {
                    Color.clear.frame(width: 36, height: 36)
                    title(colors)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let tab { controls(tab, colors) }
        }
        .padding(.trailing, tab == nil ? 12 : 7)
        .fixedSize()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { natural = $0 }
        .frame(width: width, alignment: .leading)
        .mask(alignment: .leading) {
            // The name fades out where a neighbour's island cuts it.
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: cut ? 0.8 : 1),
                                   .init(color: .black.opacity(cut ? 0 : 1), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .opacity(model.strength)
        .frame(height: height)
        .background {
            IslandBacking(shape: shape, colors: colors, scale: scale, amount: frost, lifted: main, active: active)
        }
        .contentShape(shape)
        // Hidden until measured: an island of unknown width drew full length for a frame before it was cut.
        .opacity(natural == 0 ? 0 : 1)
        .contextMenu { menu }
        .onChange(of: width, initial: true) { _, now in shows(now ?? 0) }
    }

    /// The hovered tab's controls, as on the full sidebar's rows: camera, microphone and sound while in use, and close.
    private func controls(_ tab: TabItem, _ colors: Palette) -> some View {
        HStack(spacing: 4) {
            TabMediaIndicators(tab: tab, colors: colors, commands: commands)
            RailTabCloseButton(tab: tab, colors: colors, commands: commands)
        }
    }

    private var tabItem: TabItem? { info.tab }

    private func title(_ colors: Palette) -> some View {
        HStack(spacing: 6) {
            // The sidebar's own text size and one weight, never scaled: only the icon grows. The island's emphasis is
            // its frost and the ink, which animate, never a size or weight that reflows from one name to the next.
            Text(name).font(.system(size: RailHover.nameSize, weight: .medium)).foregroundStyle(main ? colors.text : colors.secondary)
                // A long name fades out at its end, as tabs do in Top Tabs, never three dots.
                .fadeTruncated()
            if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(colors.secondary).lineLimit(1) }
        }
        .frame(maxWidth: 220, alignment: .leading)
    }

    private var active: Bool {
        if case .tab(let id) = item.key.kind { return id == state.activeTabID }
        return false
    }

    private var info: RailItemInfo { RailItemInfo(state: state, kind: item.key.kind, commands: commands) }
    private var name: String { info.name }
    private var detail: String? { info.detail }
    private func activate() { info.activate() }
    private var menu: some View { info.menu }
}

/// What a rail item is and does, for the rows that stand in for its tile (Magnify's islands, Widen's rows): its name,
/// a detail (a group's tab count), what a click does, and its menu.
@MainActor
struct RailItemInfo {
    let state: BrowserState
    let kind: RailItemKind
    weak var commands: BrowserCommands?

    var name: String {
        switch kind {
        case .tab(let id): state.tab(id)?.displayTitle ?? ""
        case .folder(let id): state.folders.first { $0.id == id }?.name ?? ""
        case .newTab: "New Tab"
        }
    }

    var detail: String? {
        guard case .folder(let id) = kind, let folder = state.folders.first(where: { $0.id == id }) else { return nil }
        if folder.isClosed == true { return "Hidden" }
        return "\(state.tabs(inSubtree: folder).count)"
    }

    var tab: TabItem? {
        if case .tab(let id) = kind { return state.tab(id) }
        return nil
    }

    func activate() {
        switch kind {
        case .tab(let id):
            if NSEvent.modifierFlags.contains(.option) { commands?.peekTab(id) } else { state.select(id) }
        case .folder(let id):
            if state.folders.first(where: { $0.id == id })?.isClosed == true { state.reopenFolder(id) } else { state.toggleFolder(id) }
        case .newTab:
            commands?.newTab()
        }
    }

    @ViewBuilder var menu: some View {
        switch kind {
        case .tab(let id):
            if let tab = state.tab(id) { TabContextMenu(tab: tab, state: state, commands: commands) }
        case .folder(let id):
            if let folder = state.folders.first(where: { $0.id == id }) { FolderContextMenu(folder: folder, state: state, commands: commands) }
        case .newTab:
            EmptyView()
        }
    }
}

// MARK: - Widen

/// A wide copy of the icon rail with labels and the full sidebar’s tab rows.
private struct RailWidenPanel: View {
    let state: BrowserState
    let chrome: ChromeModel
    let size: CGSize
    weak var commands: BrowserCommands?

    var body: some View {
        let model = chrome.rail
        let out = model.expanded
        if let anchor = model.anchor {
            let rail = flipped(anchor, in: size)
            let full = max(model.expandWidth(), rail.width)
            // The whole panel fades in over the rail's own tiles, which step aside once it is out, and fades and narrows back
            // onto them, there again from the start of closing (`RailHoverModel.covered`): tiles and rows hand over to each
            // other, never swapped in one frame.
            ZStack(alignment: .leading) {
                RailExpandBackdrop(state: state, raised: out, named: true)
                    .animation(out ? RailHover.reveal : RailHover.handover) { $0.opacity(out ? 1 : 0) }
                    .allowsHitTesting(false)
                SidebarRail(state: state, chrome: chrome, commands: commands, namedWidth: full)
                    .frame(width: full, height: rail.height)
                    .frame(width: out ? full : rail.width, alignment: .leading)
                    .clipped()
                    .animation(out ? RailHover.reveal : RailHover.handover) { $0.opacity(out ? 1 : 0) }
            }
            .frame(width: out ? full : rail.width, height: rail.height)
            .contentShape(Rectangle())
            .animation(out ? RailHover.reveal : RailHover.conceal, value: out)
            .offset(x: rail.minX, y: rail.minY)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .opacity(model.shown ? 1 : 0)
            .animation(nil, value: model.shown)
            .allowsHitTesting(out)
        }
    }
}
