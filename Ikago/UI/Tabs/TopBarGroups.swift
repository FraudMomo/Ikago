import SwiftUI

/// Tab groups in the Top Tabs row: a chip in the group's color leads its tabs, a click collapses or
/// expands them (the same open state as the sidebar's), and a line in the color runs under the group's tabs. Hidden
/// groups leave the row and come back from `HiddenGroupsButton`. Where groups show is `GroupPlacement`.
enum TopRowEntry: Identifiable {
    case chip(TabFolder, count: Int)
    case item(TabListItem, group: TabFolder?)

    var id: String {
        switch self {
        case .chip(let folder, _): "chip:" + folder.id
        case .item(let item, _): item.id
        }
    }

    var item: TabListItem? { if case .item(let item, _) = self { item } else { nil } }
    var group: TabFolder? {
        switch self {
        case .chip(let folder, _): folder
        case .item(_, let group): group
        }
    }

    /// The row in order: each group's chip, then its tabs (all of them while open; only the active tab while collapsed, so the
    /// page on screen always has its tab), and the ungrouped tabs. Where the groups sit among them is
    /// `BrowserState.tabRowGroupOrder`: wherever each was put (the block's first, the others among the tabs), or all at the
    /// start or the end.
    @MainActor static func row(state: BrowserState, seen: inout Set<String>) -> [TopRowEntry] {
        /// A run of the row: one group (its chip and tabs) or ungrouped tabs.
        enum Piece { case group([TopRowEntry]), tabs([TopRowEntry]) }
        var pieces: [Piece] = []
        func group(_ folder: TabFolder, _ seen: inout Set<String>) -> Piece {
            let members = state.tabs(inSubtree: folder)
            let shown = folder.isOpen ? members : members.filter { $0.id == state.activeTabID }
            return .group([.chip(folder, count: members.count)] + state.listItems(shown, seen: &seen).map { .item($0, group: folder) })
        }
        let groups = state.showsGroupsInTopBar
        if groups { for folder in state.blockFolders { pieces.append(group(folder, &seen)) } }
        // The ungrouped tabs, with the groups placed among them (in the rail only, their tabs still show here, loose).
        var run: [TabItem] = []
        func flush(_ seen: inout Set<String>) {
            pieces.append(.tabs(state.listItems(run, seen: &seen).map { .item($0, group: nil) }))
            run = []
        }
        for entry in state.looseEntries {
            switch entry {
            case .tab(let tab): run.append(tab)
            case .folder(let folder):
                flush(&seen)
                if groups { pieces.append(group(folder, &seen)) }
            }
        }
        flush(&seen)
        func entries(_ pieces: [Piece]) -> [TopRowEntry] {
            pieces.flatMap { piece -> [TopRowEntry] in
                switch piece { case .group(let list), .tabs(let list): list }
            }
        }
        let isGroup: (Piece) -> Bool = { if case .group = $0 { true } else { false } }
        switch state.tabRowGroupOrder {
        case .anywhere: return entries(pieces)
        case .start: return entries(pieces.filter(isGroup) + pieces.filter { !isGroup($0) })
        case .end: return entries(pieces.filter { !isGroup($0) } + pieces.filter(isGroup))
        }
    }
}

extension TabFolder {
    /// The group's color for chips and underlines; nil for a group without one.
    var chipColor: Color? { color }

    /// A chip's width: its name, or its icon alone. The Agents chip leads with its agents' marks and, shut, ends with the
    /// icons of its tabs and their count (`members`).
    @MainActor func chipWidth(members: [TabItem]) -> CGFloat {
        let text = name.isEmpty ? 0 : min(118, CGFloat(name.count) * 6.8 + 4)
        if role == .agents {
            let accessory = AgentsGroupAccessory.width(count: members.count, open: isOpen, compact: true)
            return 20 + AgentsGroupGlyph.width(of: members) + 4 + text + (accessory > 0 ? 4 + accessory : 0) + 8 + (isOpen ? AgentsHideButton.chipRoom : 0)
        }
        let icon: CGFloat = icon == nil && !name.isEmpty ? 0 : 16
        let plus = isOpen && GroupNewTabButton.applies(to: self) ? GroupNewTabButton.chipRoom : 0
        return 20 + text + icon + (text > 0 && icon > 0 ? 4 : 0) + 8 + plus
    }
}

/// A group's chip: click to collapse or expand, right-click for the group's menu, drag to move the group (before, into
/// or after another chip, or onto a Space), and drop tabs on it to add them.
struct TopBarGroupChip: View {
    let folder: TabFolder
    let count: Int
    let state: BrowserState
    let chrome: ChromeModel
    let colors: Palette
    weak var commands: BrowserCommands?
    var onToggle: ((Bool) -> Void)? = nil
    @State private var hovering = false
    /// The pointer on New Tab in Group, which sits over the chip and takes the hover from it.
    @State private var plusHovered = false
    @State private var tabTargeted = false
    @State private var zone: GroupDropZone?
    @State private var width = MeasuredLength()
    /// The chip as drawn: narrower than its slot, which centers it.
    @State private var drawnWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var agents: Bool { folder.role == .agents }
    private var fill: AnyShapeStyle { AnyShapeStyle(folder.chipColor ?? colors.text.opacity(0.14)) }
    /// Text on the chip: dark on the light colors, white on the rest, the window's text on a plain chip. The Agents chip is
    /// translucent dark or light, with the opposite ink.
    private var ink: Color {
        if agents { return AgentsLook.ink(colors) }
        guard folder.color != nil else { return colors.text }
        return folder.colorIsLight ? .black.opacity(0.82) : .white
    }

    private var members: [TabItem] { folder.role == .agents ? state.tabs(inSubtree: folder) : [] }
    /// New Tab in Group shows at the open chip's end while the pointer is over the chip.
    private var showsPlus: Bool {
        GroupNewTabButton.applies(to: folder) && folder.isOpen && GroupNewTabButton.shows(hovering: hovering || plusHovered)
            && chrome.draggingFolderID == nil
    }

    var body: some View {
        Button {
            let opening = !folder.isOpen
            withAnimation(reduceMotion ? nil : .ikagoQuick) { state.toggleFolder(folder.id) }
            onToggle?(opening)
        } label: {
            HStack(spacing: 4) {
                if agents {
                    AgentsGroupGlyph(members: members, colors: colors)
                } else if folder.icon != nil || folder.name.isEmpty {
                    FolderIcon(folder: folder, colors: colors, size: 10.5, symbolColor: ink)
                        .frame(width: 14)
                }
                if !folder.name.isEmpty {
                    Text(folder.name).font(.system(size: 11.5, weight: .semibold)).fadeTruncated(fade: 12)
                }
                if agents {
                    AgentsGroupAccessory(members: members, open: folder.isOpen, colors: colors, ink: ink)
                        .opacity(AgentsHideButton.shows(hovering: hovering) ? 0 : 1)
                }
            }
            .foregroundStyle(ink)
            .padding(.leading, 9)
            // An open Agents chip keeps room at its end for Hide Agents Group (a shut one's icons and count give way to it).
            // An open group's chip widens into its slot's spare room for New Tab in Group while the pointer is over it.
            .padding(.trailing, 9 + (agents && folder.isOpen ? AgentsHideButton.chipRoom : 0) + (showsPlus ? GroupNewTabButton.chipRoom : 0))
            .frame(height: 22)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { drawnWidth = $0 }
            .background {
                if agents {
                    AgentsBackdrop(colors: colors, radius: 7, active: AgentActivity.shared.isUsing(members))
                } else {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(fill)
                        .opacity(folder.chipColor == nil ? 1 : (hovering ? 1 : 0.88))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(colors.accent, lineWidth: 2)
                    .opacity(tabTargeted || zone == .into ? 1 : 0)
            }
            .scaleEffect(tabTargeted || zone == .into ? 1.06 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .overlay(alignment: .trailing) {
            // Hide Agents Group, over the shut chip's icons and count (faded) or the chip's end.
            if agents && AgentsHideButton.shows(hovering: hovering) && chrome.draggingFolderID == nil {
                AgentsHideButton(state: state, colors: colors, size: 16)
                    .padding(.trailing, max(0, (width.value - drawnWidth) / 2) + 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
            // New Tab in Group, at the open chip's end.
            if showsPlus {
                GroupNewTabButton(folder: folder, ink: ink, size: 16, commands: commands) { plusHovered = $0 }
                    .padding(.trailing, max(0, (width.value - drawnWidth) / 2) + 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
        }
        .animation(.ikagoQuick, value: hovering)
        .animation(.ikagoQuick, value: showsPlus)
        .opacity(chrome.draggingFolderID == folder.id ? 0.45 : 1)
        .overlay(alignment: zone == .after ? .trailing : .leading) {
            if zone == .before || zone == .after { GroupInsertionLine(colors: colors, vertical: true) }
        }
        .animation(.ikagoQuick, value: zone)
        .animation(.ikagoQuick, value: tabTargeted)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width.value = $0 }
        .onDrag {
            chrome.beginFolderDrag(folder.id)
            return GroupDrag.provider(folder.id)
        } preview: {
            GroupDragPreview(folder: folder, colors: colors)
        }
        .onDrop(of: [.ikagoTab, .ikagoGroup], delegate: FolderHeaderDropDelegate(
            folder: folder, state: state, chrome: chrome, length: width,
            tabTargeted: $tabTargeted, zone: $zone, horizontal: true))
        .onChange(of: chrome.draggingFolderID) { _, id in if id == nil { zone = nil } }
        .contextMenu { FolderContextMenu(folder: folder, state: state, commands: commands) }
        .help("\(folder.name.isEmpty ? "Group" : folder.name) · \(count) \(count == 1 ? "tab" : "tabs") — click to \(folder.isOpen ? "collapse" : "expand")")
        .accessibilityLabel(folder.name.isEmpty ? "Tab group" : folder.name)
        .accessibilityValue(folder.isOpen ? "Expanded" : "Collapsed")
    }
}

/// A group's color in the row: a 2 pt line along the bottom of its tabs. Around the active folder tab an outline in the
/// same color follows its arch (`AttachedTabOutline`) and meets the line at both flares, so the tab you are on rises out
/// of its group's line.
struct TopBarGroupLine: ViewModifier {
    let group: TabFolder?
    let active: Bool
    let colors: Palette
    let style: TabRowStyle
    /// The active tab is right before / after this one: its outline's flare ends `TabRowStyle.flare` into this
    /// slot, so this line starts there (running under the curve, it showed as a foot below the outline).
    var activeBefore = false
    var activeAfter = false
    /// A chip right after another group's tabs: its line starts a little in, so two groups' lines read as two.
    var afterGroup = false
    /// Which part of the group's width this piece spans (0 to 1 from its start): the Agents group's rainbow runs across
    /// the whole group, so each piece shows its own part of it.
    var slice: ClosedRange<CGFloat> = 0...1

    static let width: CGFloat = 2
    static let groupGap: CGFloat = 4

    func body(content: Content) -> some View {
        let color: AnyShapeStyle? = group.map {
            if $0.role == .agents { return AnyShapeStyle(AgentsGradient.slice(slice.lowerBound, slice.upperBound)) }
            return AnyShapeStyle($0.chipColor ?? colors.text.opacity(0.25))
        }
        let flare = style.flare
        content
            .overlay(alignment: .bottom) {
                if let color, !active {
                    Rectangle().fill(color).frame(height: Self.width)
                        .padding(.leading, (activeBefore ? flare : 0) + (afterGroup ? Self.groupGap : 0))
                        .padding(.trailing, activeAfter ? flare : 0)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if let color, active {
                    // Inset by half the stroke, so its flares end on the same line as the neighbours' lines.
                    AttachedTabOutline()
                        .stroke(color, style: StrokeStyle(lineWidth: Self.width, lineCap: .butt, lineJoin: .round))
                        .padding(.vertical, Self.width / 2)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// The active tab's arch (`AttachedTabShape`) without its bottom edge, for the group outline.
struct AttachedTabOutline: Shape {
    func path(in rect: CGRect) -> Path {
        var path = AttachedTabShape().path(in: rect)
        // The shape closes along its bottom; drawing it open leaves only the flares, sides and top.
        path = Path { open in
            var first = true
            path.forEach { element in
                switch element {
                case .move(let to): open.move(to: to); first = false
                case .line(let to): open.addLine(to: to)
                case .quadCurve(let to, let control): open.addQuadCurve(to: to, control: control)
                case .curve(let to, let c1, let c2): open.addCurve(to: to, control1: c1, control2: c2)
                case .closeSubpath: break
                }
            }
            _ = first
        }
        return path
    }
}

/// Lists the Space's hidden groups in the tab row; choosing one shows it again with its tabs.
struct HiddenGroupsButton: View {
    let state: BrowserState
    let colors: Palette
    weak var commands: BrowserCommands?

    static let width: CGFloat = 34

    var body: some View {
        let hidden = state.closedFolders
        Menu {
            TabGroupsMenu(state: state, commands: commands)
        } label: {
            HStack(spacing: 2) {
                Image(systemName: "square.stack.3d.down.right").font(.system(size: 12, weight: .medium))
                Text("\(hidden.count)").font(.system(size: 9.5, weight: .bold).monospacedDigit())
            }
            .foregroundStyle(colors.secondary)
            .padding(.horizontal, 6).frame(height: 26)
            // Plain in the row, like the + beside the tabs: a fill under the pointer.
            .chromeHover(Capsule(), colors, glass: false)
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .tint(colors.secondary)
        .fixedSize()
        .frame(width: Self.width, height: SidebarTopTabs.tabHeight)
        .help("Hidden groups: \(hidden.map(\.name).joined(separator: ", "))")
        .accessibilityLabel("Hidden groups")
    }
}
