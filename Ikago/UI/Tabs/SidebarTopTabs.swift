import SwiftUI

/// Top Tabs' tab row (Settings ▸ Layout ▸ Window ▸ Layout): the Space's tabs on the window's surface above the page card,
/// while the rail keeps the Space, pins and groups; with the rail hidden, pinned tabs lead the row as icon-only tabs.
/// The active tab grows out of the card's top edge in the card's own color, with concave flares, so tab and card read as
/// one shape; the others are quiet pills. Full Width and Page Title draw the row the same: they differ only in the
/// address bar below it.
struct SidebarTopTabs: View {
    let state: BrowserState
    let chrome: ChromeModel
    weak var commands: BrowserCommands?
    /// Room on the leading edge for the window's traffic lights.
    var leadingReserve: CGFloat = 0
    @State private var edges = TabScrollEdges()
    /// After a tab closes under the pointer, the others keep their width (the next tab's close
    /// button lands where the pointer already is) until the pointer leaves the row; then they reflow together.
    @State private var heldWidth: CGFloat?
    @State private var pointerInRow = false
    @State private var lastWidth = WidthMemory()
    /// Group chip opened from the Top Tabs strip: kept at the leading edge until the active tab or Space changes.
    @State private var revealedFolderID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let tabHeight: CGFloat = 34
    /// Tall enough that the tabs centre on the sidebar's top row, level with the traffic lights.
    static func height(_ state: BrowserState) -> CGFloat { state.sidebarRowCenter + tabHeight / 2 }
    /// Keeps the first tab's flare clear of the page card's rounded corner.
    static let edgeInset: CGFloat = 16

    var body: some View {
        var seen = Set<String>()
        // Group chips and their tabs first (`TopRowEntry`, when groups show here), then the ungrouped tabs.
        let entries = TopRowEntry.row(state: state, seen: &seen)
        let items = entries.compactMap(\.item)
        // Without the rail, pinned tabs lead the row as icon-only tabs, so the tabs never depend on the sidebar.
        let pins = state.pinsInTabRow ? state.pinnedTabs : []
        // The Chats section leads the row after the pins when they do (`chatsInTabRow`): its chip, then its chats.
        let chats = state.chatsInTabRow && !state.chatTabs.isEmpty ? state.chatTabs : []
        let chatTiles = state.chatsHidden || state.chatsCollapsed ? [] : chats
        let pinsWidth = CGFloat(pins.count + chatTiles.count + (chats.isEmpty ? 0 : 1)) * Self.pinnedWidth
        let chipsWidth = entries.reduce(CGFloat(0)) { total, entry in
            if case .chip(let folder, _) = entry { return total + Self.chipSlot(folder, state: state) }
            return total
        }
        // The hidden groups' own button, unless Tab Groups is placed somewhere in Top Tabs (Customize): then that is it.
        let hiddenGroups = state.showsGroupsInTopBar && state.addsTabGroupsButton(in: .tabRowLeading)
        // Controls placed at the row's start and far end (Customize ▸ Top Tabs).
        let before = state.visibleChromeItems(state.chromeLayout.tabRowLeading)
        let after = state.visibleChromeItems(state.chromeLayout.tabRowTrailing)
        let controlsWidth = CGFloat(before.count + after.count) * Self.controlSlot + (after.isEmpty ? 0 : 6)
        let colors = state.palette
        let style = TabRowStyle(state)
        return GeometryReader { geometry in
            let leading = leadingReserve
            let rowHeight = Self.height(state)
            let available = max(60, geometry.size.width - leading - 44 - controlsWidth - (hiddenGroups ? HiddenGroupsButton.width : 0))
            let forTabs = max(60, available - pinsWidth - chipsWidth)
            let slots = items.reduce(CGFloat(0)) { $0 + Self.slots(of: $1) }
            // Tabs share the row up to a comfortable width, keep a readable minimum, then scroll.
            let fitted = min(228, max(112, (forTabs - Self.edgeInset * 2) / max(1, slots)))
            let width = heldWidth.map { min($0, 228) } ?? fitted
            let _ = lastWidth.value = width
            let slices = Self.groupSlices(entries, itemWidth: width, state: state)
            let natural = items.reduce(Self.edgeInset * 2 + pinsWidth + chipsWidth) { $0 + width * Self.slots(of: $1) }
            HStack(spacing: 0) {
                Color.clear.frame(width: leading)
                controls(before, colors: colors, rowHeight: rowHeight)
                if hiddenGroups {
                    HiddenGroupsButton(state: state, colors: colors, commands: commands)
                        .padding(.top, rowHeight - Self.tabHeight)
                        .transition(.opacity)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(pins) { tab in pinnedTab(tab, colors: colors).recordLayout("top-tab-\(tab.id)").tabSlot() }
                        if !chats.isEmpty {
                            chatsChip(colors: colors).tabSlot()
                            ForEach(chatTiles) { tab in chatTab(tab, colors: colors).recordLayout("top-tab-\(tab.id)").tabSlot() }
                        }
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            switch entry {
                            case .chip(let folder, let count):
                                TopBarGroupChip(folder: folder, count: count, state: state, chrome: chrome, colors: colors, commands: commands) { opening in
                                    revealedFolderID = opening ? folder.id : (revealedFolderID == folder.id ? nil : revealedFolderID)
                                }
                                    .padding(.horizontal, 3)
                                    .frame(width: Self.chipSlot(folder, state: state), height: Self.tabHeight)
                                    .background(ActiveTabScrollAnchor(active: revealedFolderID == folder.id, alignLeading: true))
                                    .modifier(TopBarGroupLine(group: folder.isOpen ? folder : nil, active: false, colors: colors, style: style,
                                                              activeBefore: entries[safe: index - 1]?.item?.containsTab(state.activeTabID) == true,
                                                              activeAfter: entries[safe: index + 1]?.item?.containsTab(state.activeTabID) == true,
                                                              afterGroup: entries[safe: index - 1]?.group != nil,
                                                              slice: slices[index]))
                                    .recordLayout("top-chip-\(folder.id)")
                                    .tabSlot()
                            case .item(let item, let group):
                                itemView(item, width: width * Self.slots(of: item), colors: colors, style: style, group: group,
                                         activeBefore: entries[safe: index - 1]?.item?.containsTab(state.activeTabID) == true,
                                         activeAfter: entries[safe: index + 1]?.item?.containsTab(state.activeTabID) == true,
                                         slice: slices[index])
                                    .tabSlot()
                            }
                        }
                    }
                    .coordinateSpace(name: "ikago-tab-document")
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, Self.edgeInset)
                }
                .revealActiveTab()
                .scrollIndicators(.never)
                // Tabs that fit have nowhere to scroll: a swipe leaves them still instead of rubber-banding the row.
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .onScrollGeometryChange(for: TabScrollEdges.self) { geometry in
                    // Only fade for tabs beyond the edge, not for the strip's own end padding.
                    var value = TabScrollEdges()
                    value.leading = geometry.visibleRect.minX > Self.edgeInset
                    value.trailing = geometry.visibleRect.maxX < geometry.contentSize.width - Self.edgeInset
                    return value
                } action: { _, value in edges = value }
                .mask(TabStripEdgeFade(edges: edges))
                .onHover { inside in
                    pointerInRow = inside
                    if !inside, heldWidth != nil { heldWidth = nil }
                }
                .onChange(of: items.count) { old, new in if new > old { heldWidth = nil } }
                .onChange(of: state.activeTabID) { _, _ in revealedFolderID = nil }
                .onChange(of: state.activeSpaceID) { _, _ in revealedFolderID = nil }
                // Only as tall as the tabs: a scroll view takes every click in its frame, and the strip above the tabs
                // belongs to the window (drag to move, double-click to zoom).
                .frame(width: min(natural, available), height: Self.tabHeight)
                .frame(height: rowHeight, alignment: .bottom)
                .recordLayout("sidebar-top-tabs")
                SidebarTopNewTabButton(colors: colors) { commands?.newTab() }
                    .padding(.top, rowHeight - Self.tabHeight)
                Spacer(minLength: 0)
                controls(after, colors: colors, rowHeight: rowHeight).padding(.trailing, 6)
            }
            .frame(width: geometry.size.width, height: rowHeight, alignment: .leading)
        }
        .frame(height: Self.height(state))
        // Empty space in the row moves the window, as in every other bar. The card's top edge runs along its foot.
        .background {
            WindowDragArea()
            let corner = state.topTabsCardCorner > 0 ? PageCardCornerEdge.extent(state.topTabsCardCorner) : 0
            PageCardTopEdge(color: style.ring, leadingCorner: corner, trailingCorner: corner)
        }
        // The strip is the window's surface, the Space's color: light or dark by that color, as the sidebar is.
        .environment(\.colorScheme, colors.surfaceIsDark ? .dark : .light)
        .stripDrop(state: state, chrome: chrome)
        .tabStripMotion(TabMotionKey(ids: pins.map(\.id) + (chats.isEmpty ? [] : ["chats"] + chatTiles.map(\.id)) + entries.map(\.id), held: heldWidth != nil), space: state.activeSpaceID, reduceMotion: reduceMotion)
    }

    static let pinnedWidth: CGFloat = 44
    /// A placed control's room in the row: the toolbar's button, with a little air.
    static let controlSlot: CGFloat = 30

    /// Controls placed in the row, level with the tabs. Empty space between them still moves the window.
    @ViewBuilder private func controls(_ items: [ChromeItem], colors: Palette, rowHeight: CGFloat) -> some View {
        if !items.isEmpty {
            HStack(spacing: 2) {
                ForEach(items) { item in
                    ChromeItemView(item: item, state: state, colors: colors, commands: commands, size: 28)
                }
            }
            .frame(height: Self.tabHeight)
            .padding(.top, rowHeight - Self.tabHeight)
            .padding(.horizontal, 1)
            .transition(.opacity)
        }
    }

    /// A group chip's slot in the row, with a little room on each side.
    static func chipSlot(_ folder: TabFolder, state: BrowserState) -> CGFloat {
        folder.chipWidth(members: folder.role == .agents ? state.tabs(inSubtree: folder) : []) + 6
    }

    /// Where each entry sits within its group's width (0 to 1): the chip and tabs of the Agents group take their part of
    /// its one rainbow, so the line under them and around the active tab runs unbroken. Other entries get all of it.
    private static func groupSlices(_ entries: [TopRowEntry], itemWidth: CGFloat, state: BrowserState) -> [ClosedRange<CGFloat>] {
        func length(_ entry: TopRowEntry) -> CGFloat {
            switch entry {
            case .chip(let folder, _): chipSlot(folder, state: state)
            case .item(let item, _): itemWidth * slots(of: item)
            }
        }
        var totals: [String: CGFloat] = [:]
        for entry in entries { if let group = entry.group { totals[group.id, default: 0] += length(entry) } }
        var used: [String: CGFloat] = [:]
        return entries.map { entry in
            guard let group = entry.group, group.role == .agents, let total = totals[group.id], total > 0 else { return 0...1 }
            let start = used[group.id, default: 0]
            used[group.id] = start + length(entry)
            return (start / total)...((start + length(entry)) / total)
        }
    }

    private func pinnedTab(_ tab: TabItem, colors: Palette) -> some View {
        let active = tab.id == state.activeTabID
        let tabColors = active ? state.topTabsBarPalette : colors
        return AttachedTab(width: Self.pinnedWidth, active: active, colors: colors, style: TabRowStyle(state)) { _ in
            FaviconView(tab: tab, size: 15).opacity(tab.isUnloaded && !active ? 0.6 : 1)
                .attentionCorner(tab, active: active, surface: "top")
                .environment(\.colorScheme, tabColors.surfaceIsDark ? .dark : .light)
        }
        .tabSelectionTint(chrome.selectedTabIDs.contains(tab.id), colors: colors)
        .tabNumber(tab.id, state: state, chrome: chrome, colors: colors, alignment: .topTrailing,
                   padding: EdgeInsets(top: 2, leading: 0, bottom: 0, trailing: 2))
        .onTapGesture { TabClick.handle(tab, state: state, chrome: chrome, commands: commands) { state.select(tab.id) } }
        .help(tab.displayTitle)
        .tabPeek(tab, commands: commands)
        .tabInteractions(tab, state: state, chrome: chrome, commands: commands)
    }

    /// A chat in the tab row: a pinned tab's icon tab, on a quiet wash of its site's color.
    private func chatTab(_ tab: TabItem, colors: Palette) -> some View {
        let wash = ChatSites.tint(of: tab.url).map { Color(hex: $0) } ?? colors.text
        return pinnedTab(tab, colors: colors)
            .background { TabRowStyle.pill.fill(wash.opacity(colors.isDark ? 0.18 : 0.12)).padding(TabRowStyle.pillInset) }
    }

    /// The Chats section's tab in the row: its glyph (dimmed while the section is hidden) with the chats' news while it is
    /// folded. A click folds the section, or shows it when hidden; its menu hides and moves it.
    private func chatsChip(colors: Palette) -> some View {
        let hidden = state.chatsHidden, open = !state.chatsCollapsed
        let news = state.chatsAttention
        let label = hidden ? "Show Chats" : open ? "Collapse Chats" : "Expand Chats"
        return AttachedTab(width: Self.pinnedWidth, active: false, colors: colors, style: TabRowStyle(state)) { _ in
            ChatsGlyph(size: 20).opacity(hidden ? 0.4 : 1)
                .overlay(alignment: .topTrailing) {
                    if !hidden && !open && news != .none { AttentionBadge(attention: news).recordLayout("attention-chats-header").offset(x: 6, y: -5) }
                }
        }
        .onTapGesture { withAnimation(.ikago) { if hidden { state.setChatsHidden(false) } else { state.setChatsCollapsed(open) } } }
        .contextMenu { ChatsSectionMenu(state: state) }
        .help(label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hidden ? "Chats hidden" : "Chats")
        .accessibilityValue(hidden ? "" : open ? "expanded" : "collapsed" + (news.spokenLabel.map { ", \($0)" } ?? ""))
        .accessibilityAddTraits(.isButton)
        .recordLayout("top-chats-chip")
    }

    private static func slots(of item: TabListItem) -> CGFloat {
        if case .group(let tabs) = item { return 0.72 * CGFloat(tabs.count) + 0.2 }
        return 1
    }

    @ViewBuilder private func itemView(_ item: TabListItem, width: CGFloat, colors: Palette, style: TabRowStyle, group: TabFolder?,
                                       activeBefore: Bool, activeAfter: Bool, slice: ClosedRange<CGFloat>) -> some View {
        itemBody(item, width: width, colors: colors, style: style)
            .modifier(TopBarGroupLine(group: group, active: item.containsTab(state.activeTabID), colors: colors, style: style,
                                      activeBefore: activeBefore, activeAfter: activeAfter, slice: slice))
    }

    @ViewBuilder private func itemBody(_ item: TabListItem, width: CGFloat, colors: Palette, style: TabRowStyle) -> some View {
        switch item {
        case .tab(let tab):
            let active = tab.id == state.activeTabID
            let tabColors = active ? style.activePalette : colors
            AttachedTab(width: width, active: active, colors: colors, style: style) { hovering in
                AttachedTabLabel(tab: tab, active: active, hovering: hovering, colors: tabColors, commands: commands) {
                    // Set before the close, so the row never lays out once at the wider width.
                    if pointerInRow { heldWidth = lastWidth.value }
                    commands?.closeTab(tab.id)
                }
                .environment(\.colorScheme, tabColors.surfaceIsDark ? .dark : .light)
            }
            .tabSelectionTint(chrome.selectedTabIDs.contains(tab.id), colors: colors)
            .tabNumber(tab.id, state: state, chrome: chrome, colors: colors, padding: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 10))
            .onTapGesture {
                TabClick.handle(tab, state: state, chrome: chrome, commands: commands) { state.select(tab.id) }
            }
            .tabPeek(tab, commands: commands)
            .tabInteractions(tab, state: state, chrome: chrome, commands: commands)
            .recordLayout("top-tab-\(tab.id)")
        case .group(let tabs):
            let active = tabs.contains { $0.id == state.activeTabID }
            let tabColors = active ? style.activePalette : colors
            AttachedTab(width: width, active: active, colors: colors, style: style) { hovering in
                HStack(spacing: 3) {
                    ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                        if index > 0 && hovering {
                            SplitTabButton(symbol: "rectangle.split.2x1", label: "Separate Tabs", colors: tabColors, filled: false) {
                                if let first = tabs.first { state.unsplitGroup(containing: first.id) }
                            }
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                        }
                        SplitChip(tab: tab, focused: tab.id == state.activeTabID, colors: tabColors, compact: false, commands: commands,
                                  onClose: hovering ? { commands?.closeTab(tab.id) } : nil)
                            .frame(maxWidth: .infinity).frame(height: Self.tabHeight - 10)
                            .tabNumber(tab.id, state: state, chrome: chrome, colors: colors, padding: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 4))
                            .onTapGesture { state.select(tab.id) }
                            .tabInteractions(tab, state: state, chrome: chrome, commands: commands)
                    }
                }
                .padding(.horizontal, 6)
                .environment(\.colorScheme, tabColors.surfaceIsDark ? .dark : .light)
                .animation(.easeOut(duration: 0.12), value: hovering)
            }
        }
    }
}

/// The width the row last laid its tabs out at, kept outside SwiftUI's state so reading it never redraws the row.
private final class WidthMemory { var value: CGFloat = 0 }

/// How the row draws its tabs: the same in both address styles.
struct TabRowStyle {
    let sheet: Color
    let ring: Color
    let activePalette: Palette

    @MainActor init(_ state: BrowserState) {
        let usesPageColor = !(state.showsPaneBars && !state.showsBookmarksBar)
        sheet = usesPageColor ? state.topTabsSheetColor : state.palette.tabSheet
        activePalette = usesPageColor ? state.topTabsBarPalette : state.palette
        ring = usesPageColor && state.topTabsPageColor != nil ? activePalette.ring : state.palette.ring
    }

    /// How far the folder tab's flares reach into the slots beside it.
    var flare: CGFloat { AttachedTabShape().flare }
    /// A tab's pill on the window's surface: the hover fill.
    static let pill = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
    static let pillInset = EdgeInsets(top: 4, leading: 2, bottom: 4, trailing: 2)
}

/// One tab slot on the window's surface: a quiet pill that fills on hover; the active tab is the card's folder tab.
private struct AttachedTab<Label: View>: View {
    let width: CGFloat
    let active: Bool
    let colors: Palette
    let style: TabRowStyle
    @ViewBuilder let label: (Bool) -> Label
    @State private var hovering = false
    @Environment(\.chromeModel) private var chrome

    var body: some View {
        label(hovering)
            .frame(width: width, height: SidebarTopTabs.tabHeight)
            .background {
                if hovering && !active {
                    TabRowStyle.pill.fill(colors.hover.opacity(1.6)).padding(TabRowStyle.pillInset)
                }
                ZStack {
                    if active { selection.transition(.opacity) }
                }
                .animation(.ikagoQuick, value: active)
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            // Revealing the active tab includes its flares and the edge fade beside it, so it never looks cut off.
            .background(ActiveTabScrollAnchor(active: active).padding(.horizontal, -26))
            .recordLayout("active-tab", enabled: active)
            .onHover { inside in
                guard !inside || chrome?.coversTabs != true else { return }
                hovering = inside
            }
            .onChange(of: chrome?.coversTabs == true) { _, now in if now, hovering { hovering = false } }
            .animation(.easeOut(duration: hovering ? 0.1 : 0.2), value: hovering)
    }

    /// The card's color, its flares landing on the card's top edge (the slot's foot), and the card's hairline up the arch.
    @ViewBuilder private var selection: some View {
        AttachedTabShape().fill(style.sheet)
        // Half a stroke inside the fill's edge, like the hairline along the card's top edge it continues.
        AttachedTabOutline().stroke(style.ring, lineWidth: PageCardEdge.width).padding(PageCardEdge.width / 2)
    }
}

private struct AttachedTabLabel: View {
    let tab: TabItem
    let active: Bool
    let hovering: Bool
    let colors: Palette
    weak var commands: BrowserCommands?
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let news = tab.attention.visible(whileActive: active)
        HStack(spacing: 8) {
            ZStack {
                FaviconView(tab: tab, size: 14).opacity(tab.isLoading ? 0.35 : 1)
                if tab.isLoading { ProgressView().controlSize(.mini).scaleEffect(0.6) }
            }
            .frame(width: 16, height: 16)
            Text(tab.displayTitle).font(.system(size: 12.5, weight: active ? .medium : .regular))
                .fadeTruncated()
                .frame(maxWidth: .infinity, alignment: .leading)
            TabMediaIndicators(tab: tab, colors: colors, commands: commands)
            if news != .none {
                AttentionBadge(attention: news).recordLayout("attention-top-\(tab.id)")
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
            }
            // Resting tabs give the close button's room to their titles.
            if active || hovering {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                        .frame(width: 18, height: 18).contentShape(Circle())
                }
                .buttonStyle(CircleHoverButtonStyle(colors: colors))
                .help("Close Tab (⌘W)")
            }
        }
        .animation(reduceMotion ? nil : .ikagoQuick, value: news)
        .foregroundStyle(active ? colors.text : colors.secondary)
        .padding(.leading, 12).padding(.trailing, active || hovering ? 7 : 12)
        .opacity(tab.isUnloaded && !active ? 0.6 : 1)
    }
}

/// The + after the tabs, close to them; the strip's end padding still leaves room for the last tab's flare.
private struct SidebarTopNewTabButton: View {
    let colors: Palette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // As tall as a pill, so it sits level with the tabs rather than looming over them.
            Image(systemName: "plus").font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 26).contentShape(Circle())
        }
        .buttonStyle(.plain)
        // Its own Liquid Glass, brightening under the pointer, like the sidebar's controls; a soft fill without glass.
        .chromeHover(Circle(), colors)
        .glassControl(Circle(), colors)
        .foregroundStyle(colors.secondary)
        .frame(height: SidebarTopTabs.tabHeight)
        .padding(.leading, -4)
        .help("New Tab (⌘T)")
    }
}

/// A circle that fills on hover and darkens while pressed.
struct CircleHoverButtonStyle: ButtonStyle {
    let colors: Palette
    func makeBody(configuration: Configuration) -> some View { HoverCircle(configuration: configuration, colors: colors) }

    private struct HoverCircle: View {
        let configuration: Configuration
        let colors: Palette
        @State private var hovering = false
        var body: some View {
            configuration.label
                .background(Circle().fill(colors.hover.opacity(configuration.isPressed ? 2.6 : hovering ? 1.6 : 0)))
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: hovering)
        }
    }
}
