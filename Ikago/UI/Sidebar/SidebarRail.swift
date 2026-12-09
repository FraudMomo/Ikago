import SwiftUI

/// The Sidebar layout's middle state: a slim rail of icons beside the page. The traffic lights stand in a
/// column at the top (Ikago draws them there, `RailWindowControls`), then in the full sidebar's order the essentials
/// (pinned tabs) as tiles, groups as one tile each (their icon in their colour; a click opens them in place), a line, a
/// new-tab button and the loose tabs, and at the bottom the Spaces and the
/// placed controls (the sidebar button by default, which moves on to the next sidebar state). Titles show on hover; the active tab's highlight slides between tiles.
struct SidebarRail: View {
    let state: BrowserState
    let chrome: ChromeModel
    weak var commands: BrowserCommands?
    /// Magnify's copy of the rail (`RailMagnifyLayer`): only the icons, in the same places, growing in the carousel; drawn
    /// over the rail, whose tiles stay and whose own icons step aside, so the rows can lie between the tiles and icons.
    var magnified = false
    /// Show Names uses the same tiles, with room for their names beside the icons.
    var namedWidth: CGFloat?
    var isCopy: Bool { magnified || namedWidth != nil }
    /// This rail for the hover effects (`RailHover`): where its tiles measure themselves (the rail, and its list's own
    /// host), kept apart from any other rail on screen.
    @State private var surface = RailSurface()
    @State private var spaceDrag: SpaceDrag?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Room for the three traffic lights in a column.
    static let lightsHeight: CGFloat = 78

    var body: some View {
        let colors = state.palette
        let model = chrome.rail
        // Leading-aligned, with every item in the rail's 64 pt column (tiles 14 pt in), so Expand's sidebar keeps each icon
        // exactly where the rail has it and only the names grow out.
        VStack(alignment: .leading, spacing: 8) {
            // Under the Top Tabs row the lights stay in that row, beside the tabs.
            // In full screen the lights are in macOS's titlebar, so the rail's controls move up into their place.
            Color.clear.frame(height: state.showsSidebarTopTabs || state.isFullScreen ? 4 : Self.lightsHeight)
            // The sidebar button sits where the full sidebar has it: at the top when its top row holds it.
            if toggleOnTop {
                sidebarToggle(colors)
                    .modifier(RailButtonGrow(model: model, active: grows, label: toggleLabel, colors: colors))
                    .padding(.leading, Self.tileInset)
                    .opacity(hidesButtons ? 0 : 1)
                    .modifier(RailButtonArea(key: "top", model: model, reports: !isCopy))
            }
            // The controls placed at the top (Customize ▸ Icons-only sidebar, top), a column like the foot's.
            ForEach(topItems) { item in
                railItem(item, colors: colors, place: "top")
                    // The Spaces' column: each Space grows and shows its name on its own.
                    .modifier(RailButtonGrow(model: model, active: grows && !spacesColumn(item), label: label(item), colors: colors))
                    .opacity(hidesButtons ? 0 : 1)
                    .frame(width: width, alignment: namedWidth == nil ? .center : .leading)
                    .modifier(RailButtonArea(key: "top-\(item.rawValue)", model: model, reports: !isCopy))
            }
            // The Space's own part: its essentials, then its list. A two-finger swipe moves it as one, as the full sidebar
            // moves its list, and the next Space's comes in beside it, inside the rail's column.
            SpaceSwipeContent(swipe: chrome.spaceSwipe, state: state, chrome: chrome) { state, chrome in
                self.copy(for: state, chrome: chrome).spaceColumn
            }
            .frame(maxHeight: .infinity)
            .clipped()
            railFooter(colors)
            .opacity(hidesButtons ? 0 : 1)
            .frame(width: width, alignment: namedWidth == nil ? .center : .leading)
            .modifier(RailButtonArea(key: "foot", model: model, reports: !isCopy))
        }
        .padding(.bottom, 10)
        // While Expand's sidebar lies over this one, this one's items step aside: through a see-through material they
        // would show twice. (Not 0: SwiftUI stops hit-testing a view it no longer draws.)
        .opacity(!isCopy && model.covered && model.effect?.slidesOut == true && model.surface === surface ? 0.001 : 1)
        .animation(nil, value: model.covered)
        .frame(width: width, alignment: .leading)
        .railSpace(surface.rail)
        // Magnify measures each icon to place its islands. Show Names uses the list's own layout.
        .environment(\.railHover, effect == .magnify ? model : nil)
        .environment(\.railCopy, isCopy)
        // Show Names' copy shows a tab's card beside its row, as the full sidebar does. Magnify's names would be covered by
        // one, and the rail's own tiles lie under the effects.
        .environment(\.tabHoverCards, isCopy ? namedWidth != nil : effect == nil)
        // Only starts the effects: from then on their state machine reads the pointer itself (`RailHoverModel`).
        .background { if !isCopy, effect != nil { RailPointerTracker { if let point = $0 { model.pointerMoved(point, rail: surface, effect: effect) } } } }
        .onAppear { if isCopy { model.adoptOverlayList(surface.list) } else { model.appeared(surface) } }
        .onChange(of: effect) { if !isCopy { model.reset() } }
        .onDisappear { if !isCopy { model.disappeared(surface) } }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(SidebarSpaceSwipe(swipe: chrome.spaceSwipe))
        .background { if !isCopy { WindowDragArea() } }
        // The wider rail is sized to the rail's own frame, which already reaches under the title bar.
        .ignoresSafeArea(.container, edges: isCopy ? [] : .top)
        // On the Space's color: light or dark by that color, not the mode, as the sidebar is.
        .environment(\.colorScheme, colors.surfaceIsDark ? .dark : .light)
        .animation(.ikagoQuick, value: state.activeTabID)
    }

    /// The Space's essentials, a line under them in Top Tabs, and its list.
    @ViewBuilder private var spaceColumn: some View {
        let colors = state.palette
        VStack(alignment: .leading, spacing: 8) {
            // Essentials: pinned tabs as tiles at the top (Settings ▸ Show essentials). Off, they are ordinary tiles in the
            // list, or in Top Tabs icon tabs at the start of the tab row.
            if !state.pinnedTabs.isEmpty && state.pinsInRail {
                let hidden = state.hidesRailPins
                let height = CGFloat(state.pinnedTabs.count) * 42 - 6
                // At most their share of the rail between the lights and the foot (the list below takes the rest): more
                // essentials than fit scroll, with faded edges, and the lights and the foot's controls keep their places.
                OverflowScroll(axis: .vertical, focus: activePinnedID) {
                    VStack(spacing: 6) {
                        ForEach(state.pinnedTabs) { tab in tabTile(tab, colors: colors, essential: true) }
                    }
                    .padding(.horizontal, Self.tileInset)
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: hidden ? 0 : height + 8, alignment: .top)
                .clipped()
                // The adjacent stacks already provide the vertical padding.
                .padding(.vertical, -4)
                .environment(\.railItemsHidden, hidden)
                .allowsHitTesting(!hidden)
                .accessibilityHidden(hidden)
            }
            // Top Tabs: loose tabs and the + live in the tab row; the rail keeps pins and groups, under a line.
            if state.showsSidebarTopTabs && !state.pinnedTabs.isEmpty && state.pinsInRail && !state.hidesRailPins {
                Capsule().fill(colors.separator).frame(width: namedWidth == nil ? 20 : width - 2 * Self.tileInset, height: 1).frame(width: width)
                    .opacity(hidesButtons ? 0 : 1)
            }
            // The full sidebar's order and list (`SidebarOutlineList`): pinned tabs, groups, a line, New Tab, then the
            // tabs, as tiles. Rows lift and move like the full sidebar's, with the same slot where they will land.
            SidebarOutlineList(state: state, chrome: chrome, colors: colors, commands: commands, rail: railCells(colors, model: chrome.rail))
                .frame(maxHeight: .infinity)
        }
    }

    /// This rail drawn for `state`: itself, or for the next Space's copy that a swipe shows beside it (`SpaceSwipeContent`),
    /// which takes no commands.
    private func copy(for state: BrowserState, chrome: ChromeModel) -> SidebarRail {
        guard state !== self.state else { return self }
        return SidebarRail(state: state, chrome: chrome, commands: nil, magnified: magnified, namedWidth: namedWidth)
    }

    /// The active tab when it is one of the essentials, kept in view when they scroll.
    private var activePinnedID: AnyHashable? {
        state.pinnedTabs.contains { $0.id == state.activeTabID } ? state.activeTabID.map(AnyHashable.init) : nil
    }

    /// Anything above the New Tab tile (essentials, pinned tiles, groups), shown or hidden, so the line before it
    /// separates something, or anything its handle hides or brings back (`RailSectionHandle.sections`). Only the
    /// groups above the line counted, so groups placed among the tabs (made in Top Tabs), once hidden, had no handle
    /// to bring them back.
    private var hasItemsAboveNewTab: Bool {
        let sections = RailSectionHandle.sections(state)
        return !state.pinnedTabs.isEmpty || (state.showsGroupsInSidebar && !state.blockFolders.isEmpty) || sections.pins || sections.groups
    }

    /// Tiles sit this far in from the rail's leading edge: a 36 pt tile centred in its 64 pt column.
    static let tileInset: CGFloat = (BrowserState.sidebarRailWidth - 36) / 2
    private var width: CGFloat { namedWidth ?? BrowserState.sidebarRailWidth }

    /// Magnify's rows let go over the rail's own buttons so clicks reach them; the buttons grow on hover themselves.
    private var grows: Bool { effect == .magnify && !isCopy }

    /// Magnify's islands and grown buttons are the hover state: a tile's own hover fill (a second source, kept by
    /// SwiftUI's hover, which AppKit doesn't always end) stays out of the way.
    var quietHover: Bool { magnified || effect == .magnify }

    /// Magnify's copy leaves the rail's buttons out: the rail's own show through around its tiles. Show Names' copy draws
    /// them, its panel lying over the rail's; the pointer still goes through to the rail's own (`RailHoverModel.buttons`).
    private var hidesButtons: Bool { magnified && effect == .magnify }

    /// The hover effect in use: none under Reduce Motion.
    private var effect: RailHoverEffect? {
        reduceMotion ? nil : state.browserPreferences.railHoverEffect
    }

    /// The controls at the rail's foot (Settings ▸ Layout ▸ Buttons ▸ Icons-only sidebar). Downloads join
    /// them while there are any, unless a toolbar above the page already shows them.
    private var footItems: [ChromeItem] {
        var items = state.visibleChromeItems(state.chromeLayout.rail).filter { !($0 == .sidebarToggle && toggleOnTop) }
        if !state.usesTabsLayout, !items.contains(.downloads), DownloadCenter.shared.showsToolbarButton { items.append(.downloads) }
        if state.addsTabGroupsButton(in: .rail) { items.append(.tabGroups) }
        return items
    }

    @ViewBuilder private func railFooter(_ colors: Palette) -> some View {
        let items = footItems
        let buttons = ForEach(items) { item in
            railItem(item, colors: colors, place: "foot")
                .modifier(RailButtonGrow(model: chrome.rail, active: grows && !spacesColumn(item), label: label(item), colors: colors))
        }
        if namedWidth != nil && !items.isEmpty {
            VStack(alignment: .leading, spacing: 3) { buttons }
                .padding(.vertical, 4)
                .frame(width: width, alignment: .leading)
                .background {
                    if colors.glass && !reduceTransparency {
                        Color.clear
                            .glassControl(RoundedRectangle(cornerRadius: Radius.card), colors, reacts: false)
                            .padding(.horizontal, Self.tileInset - 4)
                            .allowsHitTesting(false)
                    }
                }
        } else {
            buttons
        }
    }

    /// The controls placed at the rail's top, under the traffic lights.
    private var topItems: [ChromeItem] {
        state.visibleChromeItems(state.chromeLayout.railTop)
    }

    /// Spaces placed in the rail (Customize ▸ Icons-only sidebar) with more than one: a column of them, one per Space,
    /// where the button is placed; with one Space, the button that makes another. Not placed, the rail has none.
    private func spacesColumn(_ item: ChromeItem) -> Bool { item == .spaces && state.spaces.count > 1 }

    @ViewBuilder private func railItem(_ item: ChromeItem, colors: Palette, place: String) -> some View {
        if spacesColumn(item) {
            spaces(colors)
                .padding(.leading, namedWidth == nil ? 0 : Self.tileInset)
        } else if item == .sidebarToggle {
            sidebarToggle(colors)
                .padding(.leading, namedWidth == nil ? 0 : Self.tileInset)
        } else {
            ChromeItemView(item: item, state: state, colors: colors, commands: commands, size: 32)
                .environment(\.railControlLabel, namedWidth.map {
                    RailControlLabel(name: item == .spaces ? state.activeSpace.name : item.name,
                                     width: $0 - 2 * Self.tileInset)
                })
                .environment(\.inGlassGroup, namedWidth != nil && place == "foot")
                .modifier(RailTileHover(colors: colors, quiet: quietHover, named: namedWidth != nil,
                                        circularGlass: namedWidth == nil && colors.glass && !reduceTransparency))
                .padding(.leading, namedWidth == nil ? 0 : Self.tileInset)
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
                .recordLayout("rail-\(place)-\(item.rawValue)", enabled: !isCopy)
        }
    }

    /// The rail shows the sidebar button (Customize ▸ Icons-only sidebar) and the full sidebar keeps its own in the top
    /// row: then the rail's goes to the top too, under the traffic lights, instead of the foot. Not under Top Tabs, whose
    /// toolbar holds it.
    private var toggleOnTop: Bool { Self.togglesAtTop(state) }

    static func togglesAtTop(_ state: BrowserState) -> Bool {
        let layout = state.chromeLayout
        return !state.showsSidebarTopTabs && layout.rail.contains(.sidebarToggle)
            && layout.sidebarTop.contains(.sidebarToggle)
    }

    /// Opens the full sidebar from the icons (the next step up); its menu hides the sidebar. Under Top Tabs, which has no
    /// full sidebar, it hides the rail.
    private var toggleLabel: String { state.usesTabsLayout ? "Hide Sidebar" : "Show Full Sidebar" }

    /// A control's name on its Magnify island.
    private func label(_ item: ChromeItem) -> String { item == .sidebarToggle ? toggleLabel : item.name }

    private func sidebarToggle(_ colors: Palette) -> some View {
        let tabs = state.usesTabsLayout
        return tile(symbol: "sidebar.left", label: toggleLabel, colors: colors, named: false) {
            if tabs { commands?.cycleSidebar() } else { commands?.showFullSidebar() }
        }
        .recordLayout("rail-sidebar-toggle", enabled: !isCopy)
        .contextMenu {
            if !tabs { MenuButton("Show Full Sidebar", "sidebar.left") { commands?.showFullSidebar() } }
            MenuButton("Hide Sidebar", MenuSymbol.hide) { withAnimation(.ikago) { state.sidebarVisible = false } }
        }
    }

    // MARK: Groups

    static let splitTileHeight: CGFloat = 36
    static let splitTileGap: CGFloat = 4

    static func splitRowHeight(count: Int) -> CGFloat {
        CGFloat(count) * splitTileHeight + CGFloat(max(0, count - 1)) * splitTileGap
    }

    static func splitTabIndex(at y: CGFloat, count: Int) -> Int {
        guard count > 1 else { return 0 }
        let step = splitTileHeight + splitTileGap
        return min(count - 1, max(0, Int((y + splitTileGap / 2) / step)))
    }

    /// A row's tile in the rail's list (`railCells`).
    private func railCell(_ row: SidebarOutline.Row, colors: Palette) -> AnyView {
        switch row.kind {
        case .tabs(let ids):
            let shown = ids.contains { $0 == state.activeTabID }
            if let namedWidth {
                if ids.count > 1 {
                    return AnyView(VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                            if index > 0 {
                                Rectangle().fill(colors.separator)
                                    .frame(width: namedWidth - 2 * Self.tileInset - 16, height: 1)
                                    .frame(height: Self.splitTileGap)
                                    .padding(.leading, 8)
                            }
                            OutlineTabRow(id: id, state: state, chrome: chrome, colors: colors, commands: commands, namedRail: true)
                        }
                    }
                    .frame(width: namedWidth - 2 * Self.tileInset)
                    .background {
                        if !magnified {
                            let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                            TabSelectionHighlight(shape: shape, active: shown, colors: colors)
                            if !shown { shape.fill(colors.hover) }
                        }
                    })
                }
                return AnyView(OutlineTabRow(id: ids[0], state: state, chrome: chrome, colors: colors, commands: commands, namedRail: true)
                    .frame(width: namedWidth - 2 * Self.tileInset))
            }
            if ids.count > 1 {
                let tabs = ids.compactMap(state.tab)
                return AnyView(VStack(spacing: 0) {
                    ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                        if index > 0 {
                            Rectangle().fill(colors.separator)
                                .frame(width: 18, height: 1)
                                .frame(height: Self.splitTileGap)
                        }
                        tabTile(tab, colors: colors, listed: true, inSplitPair: true)
                    }
                }
                .frame(width: 36)
                .background {
                    if !magnified {
                        let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                        TabSelectionHighlight(shape: shape, active: shown, colors: colors)
                        if !shown { shape.fill(colors.hover) }
                    }
                }
                .railTileChrome(ids.map { .tab($0) })
                .modifier(RailSplitUnsplitBadge(enabled: !magnified && !isCopy, colors: colors) {
                    if let first = ids.first { state.unsplitGroup(containing: first) }
                })
                .recordLayout("rail-split-\(ids.joined(separator: ","))", enabled: !isCopy))
            }
            return AnyView(VStack(alignment: .leading, spacing: 4) {
                ForEach(ids.compactMap(state.tab)) { tab in tabTile(tab, colors: colors, listed: true) }
            })
        case .group(let id):
            if let namedWidth {
                return AnyView(OutlineGroupHeader(id: id, state: state, chrome: chrome, colors: colors,
                                                  commands: commands, namedRail: true)
                    .frame(width: namedWidth - 2 * Self.tileInset, height: 36))
            }
            guard let folder = state.folders.first(where: { $0.id == id }) else { return AnyView(EmptyView()) }
            return AnyView(groupTile(folder, colors: colors))
        case .divider:
            return AnyView(VStack(alignment: .leading, spacing: 4) {
                if hasItemsAboveNewTab {
                    RailSectionHandle(state: state, colors: colors, width: width - 2 * Self.tileInset)
                }
                if !SidebarOutlineList.showsNewTab(state) {
                    // Under Top Tabs, or turned off: the handle alone.
                } else if let namedWidth {
                    Button { commands?.newTab() } label: { SidebarNewTabLabel(colors: colors, namedRail: true) }
                        .buttonStyle(.plain)
                        .frame(width: namedWidth - 2 * Self.tileInset)
                } else {
                    tile(symbol: "plus", label: "New Tab", colors: colors) { commands?.newTab() }
                }
            })
        case .chats:
            return AnyView(chatsCell(colors: colors))
        case .essentials:
            return AnyView(EmptyView())
        }
    }

    /// The rail's list as tiles (`OutlineRailCells`): a tab, a split row's tabs stacked, a group, the New Tab tile.
    private func railCells(_ colors: Palette, model: RailHoverModel) -> OutlineRailCells {
        let state = state
        let rowsAbove = hasItemsAboveNewTab
        let chatsHeight = ChatsLayout.railHeight(state)
        return OutlineRailCells(
            // Built in a view's body, so a cell follows what it reads (New Tab shown, the handle): built once as the outline
            // asked for the row, it kept the New Tab tile after Top Tabs took it away and the row shrank, cutting it.
            cell: { row in AnyView(ReadsState { railCell(row, colors: colors) }) },
            height: { row in
                switch row.kind {
                case .tabs(let ids): Self.splitRowHeight(count: ids.count)
                case .group: 36
                case .divider: (SidebarOutlineList.showsNewTab(state) ? 32 : 0) + (rowsAbove ? RailSectionHandle.height + 4 : 0)
                case .chats: chatsHeight
                case .essentials: 0
                }
            },
            filter: { outline in
                // Essentials (or the tab row under Top Tabs) show every pin; groups kept in the tab row stay there.
                let pinsElsewhere = state.showsPinnedGrid || state.showsSidebarTopTabs
                let groups = state.showsGroupsInSidebar
                @MainActor func keep(_ rows: [SidebarOutline.Row]) -> [SidebarOutline.Row] {
                    rows.compactMap { row in
                        // The Chats section stays in the rail whatever the pins do: it has its own handle.
                        if row.isChats { return row }
                        if row.groupID != nil {
                            guard groups else { return nil }
                            var row = row
                            row.children = keep(row.children)
                            return row
                        }
                        if pinsElsewhere || state.hidesRailPins, let id = row.tabIDs.first, state.tab(id)?.pinned == true { return nil }
                        return row
                    }
                }
                return SidebarOutline(rows: keep(outline.rows))
            },
            space: surface.list,
            onScroll: { [surface] in model.listScrolled(surface.list) },
            inset: Self.tileInset,
            pinsHidden: state.hidesRailPins, groupsHidden: state.hidesSpaceGroups,
            hasSectionHandle: rowsAbove, namedWidth: namedWidth, isCopy: magnified)
    }

    /// A group's tile: its icon in its colour (faded while its tabs sleep) and a count badge; a click (the list's) opens
    /// or shuts it, and its tabs follow it as tiles of their own.
    private func groupTile(_ folder: TabFolder, colors: Palette) -> some View {
        let tabs = state.tabs(inSubtree: folder)
        let open = folder.isOpen
        return railIcon(folder.name, colors: colors, weight: .semibold, detail: String(tabs.count)) {
            RailMagnifyIcon(kind: .folder(folder.id), iconSize: 15) { size in FolderIcon(folder: folder, colors: colors, size: size) }
                .opacity(TabItem.allAsleep(tabs, activeID: state.activeTabID) && !open ? 0.45 : 1)
                .frame(width: 36, height: 36)
                .overlay(alignment: .topTrailing) {
                    LiveFolderMarks(folder: folder, state: state, colors: colors).offset(x: -2, y: 2)
                }
        }
        .frame(height: 36)
        .background {
            // An active tab hidden in a closed group still shows where it is.
            TabSelectionHighlight(shape: RoundedRectangle(cornerRadius: Radius.row, style: .continuous),
                                  active: !open && !magnified && tabs.contains { $0.id == state.activeTabID }, colors: colors)
                .railTileChrome(.folder(folder.id))
        }
        .contentShape(RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        .modifier(RailTileHover(colors: colors, quiet: quietHover))
        .opacity(liftedAway(folderID: folder.id) ? 0.001 : 1)
        .help(effect != nil ? "" : "\(folder.name) · \(tabs.count) \(tabs.count == 1 ? "tab" : "tabs")"
              + (folder.live == nil ? "" : "\n" + state.liveFolders.help(for: folder.id)))
        .recordLayout("rail-folder-\(folder.id)", enabled: !isCopy)
        .contextMenu { FolderContextMenu(folder: folder, state: state, commands: commands) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(folder.name)
        .accessibilityAddTraits(.isButton)
    }

    /// A drag that began on Magnify's copy of the rail lifts the item out of the copy, which is out of sight for the drag:
    /// the rail's own tile steps aside too, so the item itself is what lifts, not a copy of it.
    private func liftedAway(tabID: String? = nil, folderID: String? = nil) -> Bool {
        let model = chrome.rail
        guard !isCopy, model.effect == .magnify, model.anchor != nil, model.surface === surface else { return false }
        if let tabID { return chrome.draggingTabID == tabID }
        return folderID != nil && chrome.draggingFolderID == folderID
    }

    // MARK: Tiles

    /// A tab's tile. In the list (`listed`) the list takes its clicks and drags (select, lift and move); Essentials are
    /// buttons with their own drags.
    @ViewBuilder
    func tabTile(_ tab: TabItem, colors: Palette, essential: Bool = false, listed: Bool = false, inSplitPair: Bool = false) -> some View {
        let active = tab.id == state.activeTabID
        let accessoryCount = [tab.showsSleeping, tab.cameraActive, tab.microphoneActive, tab.isPlayingAudio || tab.isMuted].filter { $0 }.count
        let face = railIcon(tab.displayTitle, colors: colors, trailing: 28 + CGFloat(accessoryCount) * 22,
                            weight: active ? .medium : .regular, dimmed: tab.showsSleeping && !active) {
            RailMagnifyIcon(kind: .tab(tab.id), iconSize: essential ? 18 : 16) { size in FaviconView(tab: tab, size: size) }
                .opacity(tab.showsSleeping && !active ? 0.55 : 1)
                .attentionCorner(tab, active: active, surface: "rail")
                .frame(width: 36, height: 36)
        }
            .frame(height: 36)
            .background {
                if essential && !colors.glassTabs && !magnified {
                    RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(colors.hover)
                }
            }
            // Essentials are glass tiles with Liquid Glass on, like the sidebar's pinned grid.
            .glassControl(RoundedRectangle(cornerRadius: Radius.row, style: .continuous), colors.forTabs,
                          active: essential && !magnified && !reduceTransparency && (namedWidth == nil || !active),
                          reacts: namedWidth == nil)
            .background {
                if inSplitPair {
                    if active && !magnified {
                        RoundedRectangle(cornerRadius: Radius.row - 2, style: .continuous).fill(colors.hover.opacity(1.6)).padding(2)
                    }
                } else {
                    TabSelectionHighlight(shape: RoundedRectangle(cornerRadius: Radius.row, style: .continuous),
                                          active: active && !magnified, colors: colors)
                }
            }
            .modifier(RailTileChromeIf(kind: inSplitPair ? nil : .tab(tab.id)))
            .contentShape(RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
            .tabNumber(tab.id, state: state, chrome: chrome, colors: colors, alignment: .topTrailing,
                       padding: EdgeInsets(top: -3, leading: 0, bottom: 0, trailing: -3))
            .recordLayout("rail-tab-\(tab.id)", enabled: !isCopy && !(essential && state.hidesRailPins))
        if listed {
            face
                .opacity(liftedAway(tabID: tab.id) ? 0.001 : 1)
                .modifier(RailTileHover(colors: colors, quiet: quietHover))
                .modifier(RailTileExtras(tab: tab, colors: colors, magnified: magnified, named: namedWidth != nil, state: state, commands: commands))
                .accessibilityElement(children: .combine)
                .accessibilityLabel(tab.spokenTitle)
                .accessibilityAddTraits(.isButton)
        } else {
            let glassTile = essential && colors.glassTabs && !magnified && !reduceTransparency && namedWidth == nil
            Button { if NSEvent.modifierFlags.contains(.option) { commands?.peekTab(tab.id) } else { state.select(tab.id) } } label: { face }
                .buttonStyle(RailButtonStyle(colors: colors, quiet: quietHover, named: namedWidth != nil, glass: glassTile))
                .modifier(RailTileExtras(tab: tab, colors: colors, magnified: magnified, named: namedWidth != nil, state: state, commands: commands))
                // Essentials' drags: reorder among them, onto the page to split it, or out of the window into a new one.
                .onDrag {
                    chrome.beginTabDrag(tab.id)
                    return TabDrag.provider(tab.id)
                } preview: {
                    TabDragPreview(tab: tab, colors: colors, count: chrome.selectedTabIDs.contains(tab.id) ? chrome.selectedTabIDs.count : 1)
                }
                .tabDropTarget(tab, axis: .vertical, state: state, chrome: chrome)
        }
    }

    /// A tile's icon in its 36 pt box. Its name shows on hover, or in Magnify's tab row (`RailMagnifyRow`).
    @ViewBuilder func railIcon<Icon: View>(_ name: String? = nil, colors: Palette, trailing: CGFloat = 8,
                                                weight: Font.Weight = .regular, dimmed: Bool = false, detail: String? = nil,
                                                @ViewBuilder _ icon: () -> Icon) -> some View {
        if let namedWidth, let name {
            HStack(spacing: 4) {
                icon().frame(width: 36)
                Text(name).font(.system(size: RailHover.nameSize, weight: weight))
                    .foregroundStyle(colors.text.opacity(dimmed ? 0.5 : 1)).fadeTruncated()
                Spacer(minLength: 0)
                if let detail { Text(detail).font(.caption).foregroundStyle(colors.secondary) }
            }
            .padding(.trailing, trailing)
            .frame(width: namedWidth - 2 * Self.tileInset, alignment: .leading)
        } else {
            icon().frame(width: 36)
        }
    }

    /// The Spaces as a column of icons. Clicking the current one folds the others away, as the sidebar's dots fold
    /// (`spacesCollapsed`, shared with them): the rail then shows the current Space alone, no dots, and the order is
    /// changed once they show again.
    private func spaces(_ colors: Palette) -> some View {
        let collapsed = state.spacesCollapsed
        return VStack(spacing: 2) {
            ForEach(Array(state.spaces.enumerated()), id: \.element.id) { index, space in
                if space.id == state.activeSpaceID || !collapsed {
                    Group {
                        if collapsed { spaceIcon(space, collapsed: true, colors: colors) }
                        else {
                            spaceIcon(space, collapsed: false, colors: colors)
                                .spaceReorder(space.id, index: index, count: state.spaces.count, axis: .vertical, step: 28, drag: $spaceDrag, state: state)
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
            }
        }
        // The current Space's mark moves over quickly, also when a swipe switches the Space with animations off.
        .transaction(value: state.activeSpaceID) { if !reduceMotion { $0.disablesAnimations = false; $0.animation = .ikagoQuick } }
    }

    private func spaceIcon(_ space: SpaceProfile, collapsed: Bool, colors: Palette) -> some View {
        let active = space.id == state.activeSpaceID
        return Button { SpaceBar.choose(space.id, state: state, reduceMotion: reduceMotion) } label: {
            railIcon(space.name, colors: colors, weight: active ? .medium : .regular) {
                SpaceIcon(icon: space.symbol, size: 12, weight: active ? .semibold : .regular)
                    .foregroundStyle(active ? colors.text : colors.secondary)
                    .frame(width: 30, height: 26)
            }
            .background {
                if namedWidth != nil && active {
                    RoundedRectangle(cornerRadius: Radius.row).fill(colors.hover)
                }
            }
            .overlay(alignment: .trailing) {
                if namedWidth != nil && active {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(colors.secondary)
                        .padding(.trailing, 10)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RailButtonStyle(colors: colors, quiet: quietHover, named: namedWidth != nil))
        .modifier(RailButtonGrow(model: chrome.rail, active: grows, label: space.name, colors: colors))
        .help(effect == .magnify ? "" : active ? "\(space.name): click to \(collapsed ? "show" : "hide") the other Spaces" : space.name)
        .accessibilityLabel(space.name)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityAction(named: collapsed ? "Show All Spaces" : "Collapse Other Spaces") {
            SpaceBar.toggleCollapsed(state: state, reduceMotion: reduceMotion)
        }
        .contextMenu {
            SpaceContextMenu(space: space, state: state, commands: commands)
            Divider()
            MenuButton(collapsed ? "Show All Spaces" : "Collapse Other Spaces",
                       collapsed ? MenuSymbol.showSpaces : MenuSymbol.collapseSpaces) {
                SpaceBar.toggleCollapsed(state: state, reduceMotion: reduceMotion)
            }
        }
    }

    private func glyph(_ symbol: String, size: CGFloat, colors: Palette) -> some View {
        Image(systemName: symbol).font(.system(size: size, weight: .medium)).foregroundStyle(colors.secondary)
    }

    private func tile(symbol: String, label: String, colors: Palette, named: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            railIcon(label, colors: colors) {
                Group {
                    if named && symbol == "plus" {
                        RailMagnifyIcon(kind: .newTab, iconSize: 14) { size in glyph(symbol, size: size, colors: colors) }
                    } else if namedWidth != nil {
                        glyph(symbol, size: 14, colors: colors)
                            .frame(width: 26, height: 26)
                            .glassControl(Circle(), colors, active: !reduceTransparency)
                    } else {
                        glyph(symbol, size: 14, colors: colors)
                    }
                }
                .frame(width: 36, height: 32)
            }
                .frame(height: 32)
                .contentShape(RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
                .glassControl(RoundedRectangle(cornerRadius: Radius.row, style: .continuous), colors,
                              active: !magnified && namedWidth == nil)
                .modifier(RailTileChromeIf(kind: named && symbol == "plus" ? .newTab : nil))
        }
        .buttonStyle(RailButtonStyle(colors: colors, quiet: quietHover, named: namedWidth != nil))
        .help(effect == .magnify || (effect != nil && named) ? "" : label)
        .accessibilityLabel(label)
    }
}

/// The label a toolbar control uses when Show Names puts it in a wide rail row.
struct RailControlLabel {
    let name: String
    let width: CGFloat
}

extension EnvironmentValues {
    @Entry var railControlLabel: RailControlLabel? = nil
}

extension View {
    func namedRailControl(_ colors: Palette) -> some View {
        modifier(NamedRailControl(colors: colors))
    }
}

private struct NamedRailControl: ViewModifier {
    let colors: Palette
    @Environment(\.railControlLabel) private var label

    func body(content: Content) -> some View {
        if let label {
            HStack(spacing: 4) {
                content.frame(width: 36)
                Text(label.name)
                    .font(.system(size: RailHover.nameSize, weight: .medium))
                    .foregroundStyle(colors.text)
                    .fadeTruncated()
                Spacer(minLength: 0)
            }
            .padding(.trailing, 8)
            .frame(width: label.width, alignment: .leading)
            .contentShape(Rectangle())
        } else {
            content
        }
    }
}

/// `railTileChrome` for the tiles that may have no kind (a plain button).
private struct RailTileChromeIf: ViewModifier {
    let kind: RailItemKind?
    func body(content: Content) -> some View {
        if let kind { content.railTileChrome(kind) } else { content }
    }
}

/// A tab tile's sound badge, hover card and menu.
private struct RailTileExtras: ViewModifier {
    let tab: TabItem
    let colors: Palette
    let magnified: Bool
    let named: Bool
    let state: BrowserState
    weak var commands: BrowserCommands?
    @State private var hovering = false

    func body(content: Content) -> some View {
        Group {
            if named {
                content.overlay(alignment: .trailing) {
                    HStack(spacing: 3) {
                        if tab.showsSleeping { SleepingTabIcon(colors: colors) }
                        TabMediaIndicators(tab: tab, colors: colors, commands: commands)
                        if hovering { RailTabCloseButton(tab: tab, colors: colors, commands: commands) }
                    }
                    .padding(.trailing, 4)
                }
                .sidebarHover($hovering)
            } else {
                content
                    .overlay(alignment: .bottomTrailing) {
                        if !magnified {
                            TabAudioButton(tab: tab, colors: colors, commands: commands)
                                .background { if tab.isMuted || tab.isPlayingAudio { Circle().fill(colors.panel) } }
                                .offset(x: 5, y: 3)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if !magnified && hovering {
                            RailCornerBadge(symbol: "xmark", label: tab.pinned ? "Unload Tab" : "Close Tab", colors: colors) {
                                commands?.closeTab(tab.id)
                            }
                            .padding(1)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                        }
                    }
                    .sidebarHover($hovering)
                    .animation(.easeOut(duration: 0.12), value: hovering)
            }
        }
        .tabPeek(tab, commands: commands)
        .contextMenu { TabContextMenu(tab: tab, state: state, commands: commands) }
    }
}

/// Small circular badge anchored at the outer corner of a 36 pt icon-rail tile so hover actions never block clicking the tab.
private struct RailCornerBadge: View {
    let symbol: String
    let label: String
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 7.5, weight: .bold))
                .foregroundStyle(hovering ? colors.text : colors.secondary)
                .frame(width: 15, height: 15)
                .background {
                    Circle().fill(colors.panel)
                    Circle().fill(hovering ? colors.hover.opacity(1.6) : .clear)
                    Circle().strokeBorder(colors.ring, lineWidth: 0.75)
                }
        }
        .buttonStyle(.plain)
        .sidebarHover($hovering)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Shows a small top-leading Separate Tabs badge when hovering a split pair in the icon rail.
private struct RailSplitUnsplitBadge: ViewModifier {
    let enabled: Bool
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    func body(content: Content) -> some View {
        if enabled {
            content
                .overlay(alignment: .topLeading) {
                    if hovering {
                        RailCornerBadge(symbol: "rectangle.split.2x1", label: "Separate Tabs", colors: colors, action: action)
                            .padding(1)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    }
                }
                .sidebarHover($hovering)
                .animation(.easeOut(duration: 0.12), value: hovering)
        } else {
            content
        }
    }
}

/// A list tile's faint fill under the pointer (the list takes its clicks, so there is no pressed state).
struct RailTileHover: ViewModifier {
    let colors: Palette
    var quiet = false
    var named = false
    /// Circular Liquid Glass rail controls highlight inside their own `Circle()` instead of drawing a rounded square behind them.
    var circularGlass = false
    @State private var hovering = false

    func body(content: Content) -> some View {
        let fill: Color = quiet || !hovering ? .clear : named ? colors.hover : colors.text.opacity(circularGlass ? 0.10 : 0.12)
        content
            .background {
                if !circularGlass {
                    RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(fill)
                }
            }
            .overlay {
                if circularGlass {
                    Circle().fill(fill).allowsHitTesting(false)
                }
            }
            .sidebarHover($hovering)
            .animation(.easeOut(duration: hovering ? 0.1 : 0.2), value: hovering)
    }
}

/// A faint fill under the pointer, deeper while pressed.
private struct RailButtonStyle: ButtonStyle {
    let colors: Palette
    /// Magnify's copy draws no fill: the rail's own tile under it does.
    var quiet = false
    var named = false
    /// Liquid Glass tiles draw their hover/press fill over the glass surface so it isn't hidden behind it.
    var glass = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let hover = named ? colors.hover : colors.text.opacity(0.12)
        let pressed = named ? colors.hover.opacity(1.6) : colors.text.opacity(0.19)
        let fill: Color = quiet ? .clear : configuration.isPressed ? pressed : hovering ? hover : .clear
        return configuration.label
            .background {
                if !glass {
                    RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(fill)
                }
            }
            .overlay {
                if glass {
                    RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                        .fill(fill)
                        .allowsHitTesting(false)
                }
            }
            .sidebarHover($hovering)
            .animation(.easeOut(duration: hovering ? 0.1 : 0.2), value: hovering)
    }
}

/// The line above the rail's New Tab tile, which also hides what is above it: on hover it turns into a chevron, and a
/// click hides the Space's pinned tabs and groups from the rail (pins with `setRailPinsHidden`, groups with
/// `setSpaceGroupsHidden`, which the full sidebar shares), or, while any is hidden, shows them again; then the chevron
/// stays, pointing down, so the rail says something is hidden. Its menu hides or shows each on its own.
///
/// So that people find it, it shows itself as the rail comes on screen: the chevron nods twice, then settles back into
/// the line. Under Magnify the overlay takes the pointer over the rail, so there the copy's handle is the one in use and
/// the rail's own steps aside while it is covered, like the icons (`RailMagnifyIcon`).
struct RailSectionHandle: View {
    let state: BrowserState
    let colors: Palette
    @State private var hovering = false
    @State private var hinting = false
    @State private var nod = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.railHover) private var model
    @Environment(\.railCopy) private var copy
    @Environment(\.railSpace) private var space

    let width: CGFloat
    static let height: CGFloat = 13

    /// What the handle hides and brings back: the rail's pins, and the groups the sidebar lists (above the line or
    /// among the tabs).
    static func sections(_ state: BrowserState) -> (pins: Bool, groups: Bool) {
        (!state.pinnedTabs.isEmpty && (state.pinsInRail || !(state.showsPinnedGrid || state.showsSidebarTopTabs)),
         state.showsGroupsInSidebar && !state.listedFolders.isEmpty)
    }
    private var hasPins: Bool { Self.sections(state).pins }
    private var hasGroups: Bool { Self.sections(state).groups }
    private var pinsHidden: Bool { hasPins && state.hidesRailPins }
    private var groupsHidden: Bool { hasGroups && state.hidesSpaceGroups }
    private var anyHidden: Bool { pinsHidden || groupsHidden }

    private var label: String {
        let what = hasPins && hasGroups ? "Pinned Tabs and Groups" : hasPins ? "Pinned Tabs" : "Groups"
        return (anyHidden ? "Show " : "Hide ") + what
    }

    /// Magnify's copy lies over this handle: the copy's is the one shown and clicked.
    private var covered: Bool {
        guard !copy, let model, let surface = space?.surface else { return false }
        return model.covered && model.surface === surface
    }

    var body: some View {
        let shape = Capsule()
        let open = hovering || anyHidden || hinting
        Button(action: toggle) {
            // A line while everything shows; open (hovered, or something hidden), the chevron alone in its place.
            ZStack {
                if open {
                    Image(systemName: anyHidden ? "chevron.compact.down" : "chevron.compact.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(hovering || hinting ? colors.secondary : colors.tertiary)
                        .offset(y: nod ? -2 : 0)
                } else {
                    Capsule().fill(colors.separator).frame(height: 1)
                }
            }
            .frame(width: width - 16)
            .frame(width: width - 8, height: Self.height)
            .background(shape.fill(colors.text.opacity(hovering ? 0.06 : hinting ? 0.04 : 0)))
            .contentShape(shape)
            .frame(width: width)
        }
        .buttonStyle(.plain)
        .recordLayout("show-hidden-sections", enabled: anyHidden && !copy)
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .animation(.ikagoQuick, value: anyHidden)
        .animation(.easeInOut(duration: 0.35), value: hinting)
        // Not 0: SwiftUI stops hit-testing a view it no longer draws.
        .opacity(covered ? 0.001 : 1)
        .animation(nil, value: covered)
        .help(label)
        .accessibilityLabel(label)
        .contextMenu {
            if hasPins {
                MenuButton(pinsHidden ? "Show Pinned Tabs" : "Hide Pinned Tabs", pinsHidden ? MenuSymbol.show : MenuSymbol.hide) {
                    withAnimation(reduceMotion ? nil : .ikago) { state.setRailPinsHidden(!pinsHidden) }
                }
            }
            if hasGroups {
                MenuButton(groupsHidden ? "Show Groups" : "Hide Groups", groupsHidden ? MenuSymbol.show : MenuSymbol.hide) {
                    withAnimation(reduceMotion ? nil : .ikago) { state.setSpaceGroupsHidden(!groupsHidden) }
                }
            }
        }
        .task { await hint() }
    }

    /// The chevron shows as the rail comes on screen, nods twice and goes back into the line (held still under Reduce
    /// Motion).
    private func hint() async {
        guard !copy, !anyHidden else { return }
        try? await Task.sleep(for: .milliseconds(500))
        hinting = true
        if !reduceMotion {
            for _ in 0..<2 {
                try? await Task.sleep(for: .milliseconds(300))
                withAnimation(.easeOut(duration: 0.18)) { nod = true }
                try? await Task.sleep(for: .milliseconds(180))
                withAnimation(.spring(duration: 0.3, bounce: 0.4)) { nod = false }
            }
        }
        try? await Task.sleep(for: .milliseconds(1600))
        hinting = false
    }

    private func toggle() {
        let hide = !anyHidden
        withAnimation(reduceMotion ? nil : .ikago) {
            if hasPins { state.setRailPinsHidden(hide) }
            if hasGroups { state.setSpaceGroupsHidden(hide) }
        }
    }
}

/// A rail button under Magnify, hovered like the tiles: Magnify's overlay lets the pointer through over the buttons (a
/// click there is the button's), so the button itself grows a little and takes a hover fill in place, and its name shows
/// on an island beside it in the overlay (`RailButtonLabel`). Whether the pointer is on it comes from the model, which
/// reads the pointer (`hoveredButton`): the button's own hover could stay on when the overlay covered it or the app went
/// to the background.
private struct RailButtonGrow: ViewModifier {
    let model: RailHoverModel
    let active: Bool
    let label: String
    let colors: Palette
    @State private var id = UUID()
    @State private var frame: CGRect?

    func body(content: Content) -> some View {
        let key = RailHoverModel.growPrefix + id.uuidString
        let grown = active && model.hoveredButton == key
        if active {
            content
                .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(colors.text.opacity(grown ? 0.06 : 0)))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0; model.reportButton(key, frame: $0, label: label) }
                .onChange(of: label) { _, now in model.reportButton(key, frame: frame, label: now) }
                .onDisappear { model.reportButton(key, frame: nil) }
                .scaleEffect(grown ? RailHover.buttonScale : 1)
                .animation(RailHover.glide, value: grown)
        } else {
            content
        }
    }
}

/// The full sidebar's close button for a tab row.
struct RailTabCloseButton: View {
    let tab: TabItem
    let colors: Palette
    weak var commands: BrowserCommands?

    var body: some View {
        Button { withAnimation(.ikago) { commands?.closeTab(tab.id) } } label: {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(colors.hover.opacity(1.5)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(colors.secondary)
        .help("Close Tab (⌘W)")
        .accessibilityLabel("Close \(tab.displayTitle)")
        .transition(.opacity.combined(with: .scale(scale: 0.7)))
    }
}

/// Tells the hover effects where the rail's own buttons are (window coordinates from the top), so their overlay always
/// lets clicks through to them (`RailHoverModel.reportButton`).
private struct RailButtonArea: ViewModifier {
    let key: String
    let model: RailHoverModel
    let reports: Bool
    @State private var id = UUID()

    func body(content: Content) -> some View {
        if reports {
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.reportButton(key + id.uuidString, frame: $0) }
                .onDisappear { model.reportButton(key + id.uuidString, frame: nil) }
        } else {
            content
        }
    }
}

/// Builds its content in its own body, so the content follows the observable state it reads (a list cell's view is
/// otherwise made once, outside any body, and keeps what it read then).
private struct ReadsState<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
}
