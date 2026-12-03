import SwiftUI
import UniformTypeIdentifiers

/// One dot per Space (click to switch, drag to reorder: `spaceReorder`, right-click for its menu: `SpaceContextMenu`).
/// The active Space's highlight slides between dots. The sidebar's "Spaces" item. Dropping tabs or a group on another Space's dot moves them there.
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

    var body: some View {
        let shown = folded ? state.spaces.filter { $0.id == state.activeSpaceID } : state.spaces
        HStack(spacing: 4) {
            ForEach(shown) { space in
                let index = state.spaces.firstIndex { $0.id == space.id } ?? 0
                let active = space.id == state.activeSpaceID
                Button { withAnimation(.ikago) { state.switchSpace(space.id) } } label: {
                    let lit = !active && hovered == space.id
                    SpaceIcon(icon: space.symbol, size: 12, weight: active ? .semibold : .regular)
                        .foregroundStyle(active ? colors.text : lit ? colors.secondary : colors.tertiary)
                        .frame(width: 30, height: 30)
                        .background {
                            if active && (inGroup || !colors.glass) {
                                Circle().fill(colors.selected)
                                    .matchedGeometryEffect(id: "active-space", in: selection)
                            } else if lit {
                                Circle().fill(colors.hover.opacity(1.6))
                            }
                        }
                        .contentShape(Circle())
                        .glassControl(Circle(), colors, active: active)
                        .overlay {
                            Circle().strokeBorder(colors.accent, lineWidth: 2)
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
                .help(space.name)
                .contextMenu { SpaceContextMenu(space: space, state: state, commands: commands) }
                .spaceReorder(space.id, index: index, count: state.spaces.count, axis: .horizontal, step: 34, drag: $drag, state: state)
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .frame(height: 32)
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
