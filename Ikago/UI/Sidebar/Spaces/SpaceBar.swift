import SwiftUI
import UniformTypeIdentifiers

/// One dot per Space (click to switch, drag to reorder: `spaceReorder`, right-click for its menu: `SpaceContextMenu`).
/// The active Space's highlight slides between dots. A click on the Space already shown folds the others into small dots
/// (`BrowserState.spacesCollapsed`, saved) and unfolds them again, so a row of many Spaces keeps to the room of one;
/// a small dot grows under the pointer and switches to its Space like any other. The sidebar's "Spaces" item. Dropping
/// tabs or a group on another Space's dot moves them there.
/// While another control of the row is dragged (`spaceDotsFolded`), only the active Space's dot stays, so the control
/// passes one dot instead of the whole row.
struct SpaceBar: View {
    let state: BrowserState
    let colors: Palette
    weak var commands: BrowserCommands?
    @Namespace private var selection
    @State private var dropTarget: UUID?
    @State private var drag: SpaceDrag?
    /// The dot under the pointer: another Space's lights up like the sidebar's other buttons.
    @State private var hovered: UUID?
    @Environment(\.inGlassGroup) private var inGroup
    @Environment(\.spaceDotsFolded) private var folded
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A Space's dot: a full icon, or a small dot when the others are collapsed. Collapsed, the small dots sit side by side
    /// with no gap and the active Space keeps a little room on either side, so many Spaces take little more than one.
    static let fullSize: CGFloat = 30, smallSize: CGFloat = 9, spacing: CGFloat = 4, collapsedMargin: CGFloat = 3

    var body: some View {
        let shown = folded ? state.spaces.filter { $0.id == state.activeSpaceID } : state.spaces
        let collapsed = state.spacesCollapsed
        // Each dot's length along the row, spacing included, for reordering.
        let extents = state.spaces.map { space in
            space.id != state.activeSpaceID ? (collapsed ? Self.smallSize : Self.fullSize + Self.spacing)
                : Self.fullSize + (collapsed ? 2 * Self.collapsedMargin : Self.spacing)
        }
        HStack(spacing: collapsed ? 0 : Self.spacing) {
            ForEach(shown) { space in
                let index = state.spaces.firstIndex { $0.id == space.id } ?? 0
                let active = space.id == state.activeSpaceID
                let small = state.spacesCollapsed && !active
                Button { Self.choose(space.id, state: state, reduceMotion: reduceMotion) } label: {
                    let lit = !active && hovered == space.id
                    ZStack {
                        SpaceIcon(icon: space.symbol, size: 12, weight: active ? .semibold : .regular)
                            .foregroundStyle(active ? colors.text : lit ? colors.secondary : colors.tertiary)
                            .scaleEffect(small ? 0.3 : 1).opacity(small ? 0 : 1)
                        Circle().fill(lit ? colors.secondary : colors.tertiary)
                            .frame(width: lit ? 7 : 5, height: lit ? 7 : 5)
                            .scaleEffect(small ? 1 : 0.3).opacity(small ? 1 : 0)
                    }
                    .frame(width: Self.size(small: small), height: Self.fullSize)
                    .background {
                        if active && (inGroup || !colors.glass) {
                            Circle().fill(colors.selected)
                                .matchedGeometryEffect(id: "active-space", in: selection)
                        } else if lit && !small {
                            Circle().fill(colors.hover.opacity(1.6))
                        }
                    }
                    .contentShape(Capsule())
                    .glassControl(Circle(), colors, active: active)
                    .overlay {
                        Capsule().strokeBorder(colors.accent, lineWidth: 2)
                            .opacity(dropTarget == space.id ? 1 : 0)
                            .scaleEffect(dropTarget == space.id ? 1.08 : 0.9)
                    }
                    .animation(.ikagoQuick, value: dropTarget)
                    .animation(.ikagoQuick, value: lit)
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hovered = space.id } else if hovered == space.id { hovered = nil }
                }
                .onDrop(of: [.ikagoTab, .ikagoGroup], isTargeted: Binding(
                    get: { dropTarget == space.id },
                    set: { targeted in
                        if targeted, !active { dropTarget = space.id } else if dropTarget == space.id { dropTarget = nil }
                    })) { providers in
                    guard !active, let provider = providers.first else { return false }
                    let chrome = (commands as? BrowserWindowController)?.chrome
                    if provider.hasItemConformingToTypeIdentifier(UTType.ikagoGroup.identifier) {
                        // A group with its nested groups and their tabs.
                        GroupDrag.load(provider) { id in
                            chrome?.endFolderDrag()
                            withAnimation(.ikago) { state.moveFolder(id, toSpace: space.id) }
                        }
                    } else {
                        // The dragged tab and every selected tab with it (`TabDrag.companions`), from any window.
                        TabDrag.load(provider, into: state) { id in
                            chrome?.endTabDrag()
                            withAnimation(.ikago) { state.moveTab(id, toSpace: space.id) }
                            chrome?.selectedTabIDs = []
                        }
                    }
                    return true
                }
                .id(space.id)  // a row too long for the sidebar scrolls to the active Space
                .recordLayout("space-dot-\(space.id)")
                .help(active && state.spaces.count > 1
                      ? "\(space.name): click to \(state.spacesCollapsed ? "show" : "hide") the other Spaces" : space.name)
                .accessibilityLabel(space.name)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityAction(named: state.spacesCollapsed ? "Show All Spaces" : "Collapse Other Spaces") {
                    Self.toggleCollapsed(state: state, reduceMotion: reduceMotion)
                }
                .contextMenu {
                    SpaceContextMenu(space: space, state: state, commands: commands)
                    if state.spaces.count > 1 {
                        Divider()
                        MenuButton(state.spacesCollapsed ? "Show All Spaces" : "Collapse Other Spaces",
                                   state.spacesCollapsed ? MenuSymbol.showSpaces : MenuSymbol.collapseSpaces) {
                            Self.toggleCollapsed(state: state, reduceMotion: reduceMotion)
                        }
                    }
                }
                .spaceReorder(space.id, index: index, extents: extents, axis: .horizontal, drag: $drag, state: state)
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
                .padding(.horizontal, collapsed && active ? Self.collapsedMargin : 0)
            }
        }
        .frame(height: 32)
        .recordLayout("space-bar")
    }

    private static func size(small: Bool) -> CGFloat { small ? smallSize : fullSize }
}

extension SpaceBar {
    /// A click on a Space's dot: another Space is switched to; the Space already shown folds the others into small dots,
    /// or unfolds them, with the quick motion of the sidebar's other chrome (none with Reduce Motion).
    static func choose(_ id: UUID, state: BrowserState, reduceMotion: Bool) {
        if id == state.activeSpaceID {
            toggleCollapsed(state: state, reduceMotion: reduceMotion)
        } else {
            withAnimation(.ikago) { state.switchSpace(id) }
        }
    }

    static func toggleCollapsed(state: BrowserState, reduceMotion: Bool) {
        guard state.spaces.count > 1 else { return }
        withAnimation(reduceMotion ? nil : .ikago) { state.spacesCollapsed.toggle() }
    }
}

extension EnvironmentValues {
    /// Set while a control of the Space dots' row is dragged: the dots fold to the active Space's.
    @Entry var spaceDotsFolded = false
}

/// A Space icon's menu, wherever the Spaces show: a new Space, this one's name, icon, color, engine and logins, the
/// Spaces' order (Manage Spaces), and Delete. Logins are shared with the other shared Spaces, or kept apart for this
/// Space; switching changes the store its pages load from next, and copies nothing between them.
struct SpaceContextMenu: View {
    let space: SpaceProfile
    let state: BrowserState
    weak var commands: BrowserCommands?
    /// Shown from Manage Spaces itself, which needs no item to open it.
    var managing = false

    var body: some View {
        MenuButton("New Space…", MenuSymbol.newSpace) { commands?.newSpace() }
        Divider()
        MenuButton("Notes in This Space", MenuSymbol.notes) { commands?.openNotes(in: space.id) }
        MenuButton("Edit Space…", MenuSymbol.rename) { commands?.editSpace(space.id) }
        if !managing { MenuButton("Manage Spaces…", MenuSymbol.manageSpaces) { commands?.manageSpaces() } }
        Section("Logins and Cookies") {
            Toggle("Shared with Other Spaces", isOn: Binding(get: { !space.isolated },
                                                            set: { if $0 { commands?.setSpaceShared(space.id, shared: true) } }))
            Toggle("Separate for This Space", isOn: Binding(get: { space.isolated },
                                                           set: { if $0 { commands?.setSpaceShared(space.id, shared: false) } }))
        }
        Divider()
        MenuButton("Delete Space…", MenuSymbol.delete, role: .destructive) { commands?.deleteSpace(space.id) }
            .disabled(state.spaces.count < 2)
    }
}
