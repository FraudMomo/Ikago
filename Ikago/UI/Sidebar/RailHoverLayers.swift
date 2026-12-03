import AppKit
import SwiftUI

/// What the icon sidebar's hover effects draw over the page (`RailHover`), in their own window over the browser window
/// (`RailOverlay`, the same size, so window coordinates match after flipping). Everything here is placed from
/// `RailHoverModel`'s state, never measured on the fly.
struct RailHoverLayers: View {
    let state: BrowserState
    let chrome: ChromeModel
    let palette: CommandPaletteModel
    weak var commands: BrowserCommands?

    var body: some View {
        GeometryReader { geometry in
            switch state.browserPreferences.railHover {
            case .expand: RailExpandPanel(state: state, chrome: chrome, palette: palette, size: geometry.size, commands: commands)
            case .magnify: RailMagnifyLayer(state: state, chrome: chrome, size: geometry.size, commands: commands)
            case nil: EmptyView()
            }
        }
        // The overlay is a borderless window the browser window's size, square at its corners: clipped to the window's
        // own rounded shape, nothing it draws (Expand's sidebar sliding in from past the edge) squares the corner off.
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
/// sidebar's own width when out (`RailHoverModel.expandWidth`); its edge grows from the rail's while it fades in. The
/// window's traffic lights move into its top row meanwhile (`positionTrafficLights`) and stay uncovered: the panel has
/// a hole where they are, and the pointer goes through it to them.
private struct RailExpandPanel: View {
    let state: BrowserState
    let chrome: ChromeModel
    let palette: CommandPaletteModel
    let size: CGSize
    weak var commands: BrowserCommands?

    var body: some View {
        let model = chrome.rail
        let out = model.expanded
        // Read where the lights are again each time they move (`lightsMoves`): they leave the rail's column for the
        // sidebar's top row while it is out.
        let lights = model.shown && model.lightsMoves >= 0 ? model.lightFrames() : []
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
            .opacity(out ? 1 : 0)
            .offset(x: out ? 0 : -RailHover.slide)
            .animation(out ? RailHover.reveal : RailHover.conceal, value: out)
            .frame(width: full, height: rail.height, alignment: .leading)
            .opacity(model.shown ? 1 : 0)
            .animation(nil, value: model.shown)
            .allowsHitTesting(out)
            .position(x: rail.minX + full / 2, y: rail.midY)
            .frame(width: size.width, height: size.height)
            .mask { LightsHole(lights: lights.map { flipped($0, in: size) }).animation(out ? RailHover.reveal : RailHover.conceal, value: lights) }
        }
    }
}

/// Everything, less a round hole over each of the window's traffic lights, so only the lights show through, never what
/// lies around them in the window below. The holes move with the lights as they glide between the rail's column and the
/// sidebar's row (on the same curve, set by the caller).
private struct LightsHole: View {
    let lights: [CGRect]
    var body: some View {
        Rectangle().overlay {
            ForEach(Array(lights.enumerated()), id: \.offset) { _, light in
                Circle()
                    .frame(width: light.width + 0.5, height: light.height + 0.5)
                    .position(x: light.midX, y: light.midY)
                    .blendMode(.destinationOut)
            }
        }
        .compositingGroup()
    }
}

/// Expand's backdrop: what the rail sits on, carried out over the page. The window's frost when the window is
/// frosted, else the window's color; with Liquid Glass, glass over the color (glass alone would show the page through).
/// A hairline rim and a shadow while it is out.
private struct RailExpandBackdrop: View {
    let state: BrowserState
    let raised: Bool

    var body: some View {
        let colors = state.palette
        let glass = state.windowIsGlass
        let shape = RoundedRectangle(cornerRadius: glass ? Radius.card + 4 : Radius.card, style: .continuous)
        ZStack {
            if state.frostedChrome {
                SidebarVisualEffect(tint: colors.nsTint).overlay(colors.tint.opacity(WindowBackgroundView.frostTint))
            } else {
                colors.tint
                if glass { Color.clear.surface(shape, colors) }
            }
        }
        .clipShape(shape)
        .softEdge(shape, colors)
        .background(CardShadow(shape: shape, color: .black.opacity(raised ? (colors.isDark ? 0.4 : 0.16) : 0), radius: 14, x: 2))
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
                    .position(x: tile.minX + box / 2, y: tile.midY)
                    .zIndex(main ? 1 : 0)
                    .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(model.shown)
        }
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
        .background { if active { shape.fill(colors.selected.opacity(model.strength)) } }
        // No outline: the frost alone says where the island is, and a soft shadow lifts it off the page.
        .background { FrostedBacking(shape: shape, colors: colors, amount: frost) }
        .background(IslandShadow(shape: shape, color: .black.opacity((colors.isDark ? 0.28 : 0.1) * frost), radius: 6 + 8 * scale))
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

    private var tabItem: TabItem? {
        if case .tab(let id) = item.key.kind { return state.tab(id) }
        return nil
    }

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

    private var name: String {
        switch item.key.kind {
        case .tab(let id): state.tab(id)?.displayTitle ?? ""
        case .folder(let id): state.folders.first { $0.id == id }?.name ?? ""
        case .newTab: "New Tab"
        }
    }

    private var detail: String? {
        guard case .folder(let id) = item.key.kind, let folder = state.folders.first(where: { $0.id == id }) else { return nil }
        if folder.isClosed == true { return "Hidden" }
        let count = state.tabs(inSubtree: folder).count
        return "\(count)"
    }

    private func activate() {
        switch item.key.kind {
        case .tab(let id):
            if NSEvent.modifierFlags.contains(.option) { commands?.peekTab(id) } else { state.select(id) }
        case .folder(let id):
            if state.folders.first(where: { $0.id == id })?.isClosed == true { state.reopenFolder(id) } else { state.toggleFolder(id) }
        case .newTab:
            commands?.newTab()
        }
    }

    @ViewBuilder private var menu: some View {
        switch item.key.kind {
        case .tab(let id):
            if let tab = state.tab(id) { TabContextMenu(tab: tab, state: state, commands: commands) }
        case .folder(let id):
            if let folder = state.folders.first(where: { $0.id == id }) { FolderContextMenu(folder: folder, state: state, commands: commands) }
        case .newTab:
            EmptyView()
        }
    }
}
