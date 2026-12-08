import SwiftUI

/// Vertical sidebar: navigation, address, pinned tiles, the Space's folders and tabs, and
/// the Space bar. Shown on a floating glass panel, docked or revealed from the edge.
struct SidebarView: View {
    let state: BrowserState
    let chrome: ChromeModel
    let palette: CommandPaletteModel
    weak var commands: BrowserCommands?
    /// The bottom row's controls being dragged to a new place, and where each is (`chromeItemReorder`).
    @State private var itemDrag: ChromeItemDrag?
    @State private var itemWidths: ChromeItemWidths = [:]
    /// Where the reorderable row starts on screen.
    @State private var rowStart: CGFloat = 0

    var body: some View {
        let colors = state.palette
        VStack(alignment: .leading, spacing: 10) {
            topRow(colors)
            // Not while the address bar sits above the page (`showsPageAddressBar`).
            if state.chromeLayout.sidebarShowsAddress && !state.showsPageAddressBar {
                Group {
                    if chrome.isEditingAddress(of: state.activeTabID) {
                        InlineAddressField(model: palette, fontSize: 13, alignment: .left, commands: commands)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(colors.selected))
                            .addressInteractionRegion()
                            .overlay(alignment: .bottom) { PageLoadProgress(tab: state.activeTab, colors: colors).padding(.horizontal, 10) }
                    } else {
                        AddressField(state: state, colors: colors, commands: commands)
                    }
                }
                // The address moving to or from the bar above the page.
                .transition(.opacity.combined(with: .offset(y: -8)))
            }
            // One list: pins above the essentials, the essentials' row (the grid), groups, tabs. With nothing
            // above them, the essentials' band reaches up into the space over them, where a tab is dropped to go
            // above them; with pins above, it is the space between those and the grid.
            SpaceSwipeContent(swipe: chrome.spaceSwipe, state: state, chrome: chrome) { state, chrome in
                SidebarOutlineList(state: state, chrome: chrome, colors: state.palette, commands: state.isPreview ? nil : commands)
                    .padding(.top, state.pinnedTabs.contains(where: \.pinAboveGrid) ? 0 : -SidebarEssentials.band)
                    .padding(.horizontal, -SidebarOutlineList.margin)
                    .id(state.activeSpaceID).transition(.opacity.combined(with: .offset(x: 18)))
            }

            if state.showsBookmarksBar && !state.showsSidebarTopTabs { SidebarBookmarksDrawer(state: state, chrome: chrome, commands: commands) }
            SidebarFooter(state: state, chrome: chrome, colors: colors, commands: commands)
            // The bottom row, centred, as placed in Settings ▸ Layout ▸ Buttons.
            let bottom = state.visibleChromeItems(state.chromeLayout.sidebarBottom)
                + (state.addsTabGroupsButton(in: .sidebarBottom) ? [.tabGroups] : [])
            if !bottom.isEmpty {
                // Never wider than the sidebar: a row wider than its room widened the whole column with it. What doesn't
                // fit scrolls (`OverflowScroll`).
                controls(bottom, colors, height: 36, dots: true, reorder: .sidebarBottom)
                    .frame(minWidth: 0, maxWidth: .infinity).frame(height: 36).clipped()
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, state.sidebarRowTop)  // top row stays level with the traffic lights
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            WindowDragArea()  // empty sidebar space moves the window
            SidebarSpaceSwipe(swipe: chrome.spaceSwipe)
        }
        .ignoresSafeArea(.container, edges: .top)  // the top row shares the traffic-light row
        // Its glass and controls follow the Space's color, as its ink does: a white Space in dark mode is a light sidebar.
        .environment(\.colorScheme, colors.surfaceIsDark ? .dark : .light)
        .animation(.ikago, value: state.chromeLayout)
        .animation(.ikago, value: state.showsPageAddressBar)
        .animation(.ikago, value: state.showsBookmarksBar)
    }

    /// The traffic lights, the controls placed beside them, then those at the row's end, never under the lights. When
    /// the controls don't fit at full size they get smaller; when they still don't fit, the plain buttons at the end
    /// move into a "More" menu. Controls that anchor a popover (Downloads, Devices, Spaces, Share, Site Info) stay.
    private func topRow(_ colors: Palette) -> some View {
        let layout = state.chromeLayout
        let leading = state.visibleChromeItems(layout.sidebarTopLeading)
        var all = state.visibleChromeItems(layout.sidebarTop)
        if (DownloadCenter.shared.showsToolbarButton || chrome.showDownloads) && !layout.contains(.downloads) {
            all.append(.downloads)
        }
        let fit = Self.topRowFit(leading: leading.count, trailing: all, state: state)
        let split = fit.slots.map { Self.overflow(all, slots: $0) } ?? (shown: all, more: [])
        return HStack(spacing: Self.rowSpacing) {
            if !leading.isEmpty {
                controls(leading, colors, size: fit.size).recordLayout("sidebar-top-leading")
                    .padding(.leading, Self.lightsReserve(state: state))
            }
            Spacer(minLength: 0)
            controls(split.shown, colors, size: fit.size, more: split.more)
        }
        .frame(height: BrowserState.sidebarRowHeight)
        .recordLayout("sidebar-top-row")
        // Never wider than the sidebar, whatever is placed: a row wider than its room widened the whole column, and the
        // sidebar's margins were cut off on both sides.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
    }

    private static let compactSize: CGFloat = 24
    private static let rowSpacing: CGFloat = 8

    /// A glass group's width (`GlassControlGroup`: 4 pt each side, controls 2 pt apart).
    private static func groupWidth(_ count: Int, size: CGFloat) -> CGFloat {
        count == 0 ? 0 : 8 + CGFloat(count) * size + CGFloat(count - 1) * 2
    }

    /// The control size for the top row, and how many of the end's controls stay out of the More menu (nil: all), from
    /// the row's real widths: the lights' room, both groups and the gaps between them, within the sidebar's padding.
    static func topRowFit(leading: Int, trailing: [ChromeItem], state: BrowserState) -> (size: CGFloat, slots: Int?) {
        let room = CGFloat(state.sidebarWidth) - 20
        func fits(_ count: Int, _ size: CGFloat) -> Bool {
            let start = lightsReserve(state: state) + (leading > 0 ? groupWidth(leading, size: size) + rowSpacing : 0)
            return start + rowSpacing + groupWidth(count, size: size) <= room
        }
        if fits(trailing.count, 28) { return (28, nil) }
        if fits(trailing.count, compactSize) { return (compactSize, nil) }
        // The More button takes a place of its own.
        let slots = (0..<trailing.count).last { fits($0 + 1, compactSize) } ?? 0
        return (compactSize, slots)
    }

    /// Keeps popover-anchoring controls and as many others as fit, in their order; the rest go to the More menu.
    static func overflow(_ items: [ChromeItem], slots: Int) -> (shown: [ChromeItem], more: [ChromeItem]) {
        let anchored = items.filter(\.anchorsPopover)
        let room = max(0, slots - anchored.count)
        let kept = Set(items.filter { !$0.anchorsPopover }.prefix(room))
        return (items.filter { $0.anchorsPopover || kept.contains($0) }, items.filter { !$0.anchorsPopover && !kept.contains($0) })
    }

    /// Room the traffic lights take at the start of the sidebar's top row. None in full screen, where they are in the
    /// titlebar macOS slides down from the top: the controls beside them move to the row's start.
    static func lightsReserve(state: BrowserState) -> CGFloat {
        state.isFullScreen ? 0 : 79 + 8 - 10
    }

    /// A group of controls. With `reorder`, each control but the Space dots (which reorder the Spaces themselves) can be
    /// dragged to a new place in the row, saved to that zone of the layout.
    @ViewBuilder private func controls(_ items: [ChromeItem], _ colors: Palette, height: CGFloat = 34, dots: Bool = false,
                                       size: CGFloat = 28, more: [ChromeItem] = [], reorder: ChromeZone? = nil) -> some View {
        if !items.isEmpty || !more.isEmpty {
            let spacing: CGFloat = dots ? 4 : 2
            let row = HStack(spacing: spacing) {
                ForEach(items) { item in
                    let view = ChromeItemView(item: item, state: state, colors: colors, commands: commands, size: size, spacesAsDots: dots)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    if let reorder {
                        view.chromeItemReorder(item, items: items, zone: reorder, spacing: spacing, rowStart: rowStart, fixed: dots && item == .spaces,
                                               widths: $itemWidths, drag: $itemDrag, state: state)
                    } else {
                        view
                    }
                }
                if !more.isEmpty {
                    ChromeOverflowMenu(items: more, state: state, colors: colors, commands: commands, size: size)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minX } action: { if reorder != nil { rowStart = $0 } }
            .environment(\.spaceDotsFolded, dots && itemDrag != nil)
            .animation(.ikagoQuick, value: itemDrag != nil)

            GlassControlGroup(colors: colors, height: height) {
                // The bottom row, wider than the sidebar with many Spaces, scrolls inside its glass, faded where it goes
                // on. Not the top row: it fits by its own rules (smaller controls, then More), and offered less room
                // while its stack measured it, a group there took the scrolling form and shrank to a sliver.
                if dots {
                    OverflowScroll(focus: AnyHashable(state.activeSpaceID)) { row }
                } else {
                    row
                }
            }
        }
    }

}

/// The address field: the current site, with a hairline progress bar while loading.
struct AddressField: View {
    let state: BrowserState
    let colors: Palette
    weak var commands: BrowserCommands?
    @State private var hovering = false

    var body: some View {
        let tab = state.activeTab
        HStack(spacing: 4) {
            Button { commands?.showCommandPalette(newTab: false) } label: {
                HStack(spacing: 7) {
                    PrivateBadge(state: state, colors: colors)
                    if let tab { SecurityBadge(tab: tab, colors: colors) }
                    Text(label(tab)).fadeTruncated().foregroundStyle(tab == nil ? colors.secondary : colors.text)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Search or enter address (⌘L)")
            AddressFieldControls(state: state, colors: colors, commands: commands, hovering: hovering)
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.leading, 12).padding(.trailing, 7).frame(height: 36)
        // Glass as a layer behind the field: wrapped around it, it hides the field's interaction region.
        .background {
            let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            shape.fill(colors.glass ? .clear : colors.hover.opacity(hovering ? 1.8 : 1.2)).glassControl(shape, colors)
        }
        .overlay(alignment: .bottom) { PageLoadProgress(tab: tab, colors: colors).padding(.horizontal, 10) }
        .background(ExtensionPopupAnchor())
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .help("Search or enter address (⌘L)")
    }

    private func label(_ tab: TabItem?) -> String {
        tab?.addressLabel ?? "Search or enter address"
    }
}

/// Small borderless icon button for window chrome.
struct ChromeButton: View {
    let symbol: String
    let help: String
    let colors: Palette
    var size: CGFloat = 28
    var iconSize: CGFloat? = nil
    var enabled = true
    /// Overrides the palette's secondary ink.
    var foreground: Color?
    /// Off for small buttons inside lists, where glass on every row would be noise.
    var glass = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize ?? (size > 26 ? 13 : 11), weight: .medium))
                .foregroundStyle(foreground ?? (colors.glass && glass ? colors.text.opacity(0.85) : colors.secondary))
                // The icon dims when disabled, not the glass under it.
                .opacity(enabled ? 1 : 0.35)
                .frame(width: size, height: size)
                .chromeHover(Circle(), colors, glass: glass, enabled: enabled)
                .contentShape(Circle())
                .glassControl(Circle(), colors, active: glass, reacts: enabled)
                .namedRailControl(colors)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
    }
}
