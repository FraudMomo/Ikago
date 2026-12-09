import AppKit
import SwiftUI

// The sidebar list's pieces (`SidebarOutlineList`): its scroll view, the outline view and its row backgrounds, the cell
// that hosts a row's SwiftUI view, and the rows themselves.

/// The list's scroll view: the sidebar's slim overlay scroller (`SlimScroller`) at all times. AppKit resets the style to a
/// classic scroll bar, with its track down the list's edge, when a mouse is connected; this one stays overlay.
///
/// The full sidebar's essentials row is AppKit's floating group row, which AppKit hosts in a view of its own over the
/// list, not in the outline: drops there would find no destination. The scroll view takes them and hands them to the
/// outline, which works out the target from the pointer like any other.
final class OutlineScrollView: NSScrollView {
    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }

    /// AppKit puts a scroll pocket under a floating group row (the essentials' row): a blur edged with a hard line, which
    /// drew a line under the grid. Rows passing under the essentials are hidden instead (`maskUnderEssentials`), so the
    /// pocket isn't wanted. AppKit has no switch for it: what it adds beside the clip view and the scrollers is hidden,
    /// except the container that holds the floating row itself, which covers the whole list.
    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        hideScrollPocket()
    }

    override func layout() {
        super.layout()
        hideScrollPocket()
        updateBottomFade()
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        updateBottomFade()
    }

    /// Rows going on below the list fade out at its bottom edge, never cut hard by the controls under it. Only while
    /// there is more below: scrolled to the end, the last row shows whole.
    private let bottomFade = CAGradientLayer()
    private static let fadeHeight: CGFloat = 18

    private func updateBottomFade() {
        guard let document = documentView else { return }
        let more = contentView.bounds.maxY < document.frame.maxY - 1 && bounds.height > Self.fadeHeight
        wantsLayer = true
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if more {
            bottomFade.frame = layer.bounds
            bottomFade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor]
            // From the bottom edge up, in the layer's own geometry (flipped or not).
            let flipped = layer.contentsAreFlipped()
            bottomFade.startPoint = CGPoint(x: 0.5, y: flipped ? 1 : 0)
            bottomFade.endPoint = CGPoint(x: 0.5, y: flipped ? 0 : 1)
            bottomFade.locations = [0, NSNumber(value: Double(Self.fadeHeight / bounds.height)), 1]
            if layer.mask !== bottomFade { layer.mask = bottomFade }
        } else if layer.mask === bottomFade {
            layer.mask = nil
        }
        CATransaction.commit()
    }

    private func hideScrollPocket() {
        for view in subviews where view !== contentView && view !== verticalScroller && view !== horizontalScroller {
            let pocket = view.frame.size != bounds.size && !view.subviews.contains { $0 is NSTableRowView }
            if view.isHidden != pocket { view.isHidden = pocket }
        }
    }

    private var outline: NSOutlineView? { documentView as? NSOutlineView }
    /// The essentials' row as it shows now (outline coordinates): only drops there are the outline's. Elsewhere (the
    /// margins beside the rows) the scroll view takes nothing, as before.
    var essentialsRect: () -> NSRect? = { nil }
    /// Whether the drag in progress was handed to the outline (so its exit and end go there too).
    private var forwarding = false

    func takesDrops(like outline: NSOutlineView) { registerForDraggedTypes(outline.registeredDraggedTypes) }

    private func over(_ sender: any NSDraggingInfo) -> Bool {
        guard let outline, let rect = essentialsRect() else { return false }
        let point = outline.convert(sender.draggingLocation, from: nil)
        return point.y >= rect.minY && point.y < rect.maxY && point.x >= 0 && point.x < outline.bounds.width
    }
    private func update(_ sender: any NSDraggingInfo, entering: Bool) -> NSDragOperation {
        let now = over(sender)
        if now != forwarding {
            if now { forwarding = true; return outline?.draggingEntered(sender) ?? [] }
            forwarding = false
            outline?.draggingExited(sender)
            return []
        }
        return now ? outline?.draggingUpdated(sender) ?? [] : []
    }
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { update(sender, entering: true) }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { update(sender, entering: false) }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        if forwarding { forwarding = false; outline?.draggingExited(sender) }
    }
    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        forwarding ? outline?.prepareForDragOperation(sender) ?? false : false
    }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        forwarding ? outline?.performDragOperation(sender) ?? false : false
    }
    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        if forwarding { outline?.concludeDragOperation(sender) }
        forwarding = false
    }
}

/// The list's clip view: it never scrolls sideways (a drag near the edge scrolled it a few points, and the rows slid
/// under the pointer).
final class OutlineClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        rect.origin.x = 0
        return rect
    }
}

/// The outline itself: rows never take the keyboard's focus ring, and a drag starts from a row's body.
final class SidebarOutlineTable: NSOutlineView {
    /// A press that ended as a click (not a drag) on a row: the row, and how far down it the click was.
    var onClick: ((_ row: Int, _ y: CGFloat) -> Void)?
    var dragStarted = false
    /// A drag moved over the list: where it lands now (`SidebarOutlineController.updateDrop`).
    var onDragMoved: ((any NSDraggingInfo) -> NSDragOperation)?
    override var acceptsFirstResponder: Bool { false }
    /// A click in a window that isn't in front selects the tab at once, as the sidebar's rows always did.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The outline tracks the press itself (a drag starts once it moves); a press it returns from without a drag, released
    /// over the same row, is a click.
    /// Only tabs and groups lift: New Tab and the essentials' row stay put. (A nil pasteboard item alone didn't stop
    /// AppKit: it started the drag anyway and hid the row, which stayed blank.)
    override func canDragRows(with rowIndexes: IndexSet, at mouseDownPoint: NSPoint) -> Bool {
        let movable = rowIndexes.allSatisfy { row in
            guard let node = item(atRow: row) as? OutlineNode else { return false }
            switch node.row.kind {
            case .tabs, .group, .chats: return true
            case .divider, .essentials: return false
            }
        }
        return movable && super.canDragRows(with: rowIndexes, at: mouseDownPoint)
    }

    override func mouseDown(with event: NSEvent) {
        dragStarted = false
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        // Empty space below the rows is the window's, like the rest of the sidebar's empty chrome.
        if row < 0 { window?.dragFromEmptyChrome(with: event); return }
        super.mouseDown(with: event)
        guard !dragStarted, row >= 0, let up = NSApp.currentEvent, up.type == .leftMouseUp,
              self.row(at: convert(up.locationInWindow, from: nil)) == row else { return }
        onClick?(row, point.y - rect(ofRow: row).minY)
    }

    /// A drop AppKit refused although the list allows it: AppKit's own check reads its last `validateDrop`, which it
    /// skips when only the pointer moved. Whether the list takes it.
    var onDrop: ((any NSDraggingInfo) -> Bool)?
    /// AppKit is done with a drop: after the drop concludes for a drag from elsewhere, after the drag session ends for a
    /// drag from this list (AppKit's own end of that session still reads the rows as they were).
    var onDragFinished: (() -> Void)?
    /// A drag from this list is under way: from AppKit's start of the session to its end. AppKit holds the dragged rows'
    /// indexes all that time and gives their space back by them at the end, so the rows must not change until then,
    /// wherever the drop lands (this list, another list, the essentials grid, the page).
    private(set) var isDragSource = false

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        super.concludeDragOperation(sender)
        if (sender?.draggingSource as? NSView) !== self { onDragFinished?() }
    }

    override func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        isDragSource = true
        super.draggingSession(session, willBeginAt: screenPoint)
    }

    override func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        super.draggingSession(session, endedAt: screenPoint, operation: operation)
        isDragSource = false
        onDragFinished?()
    }

    /// AppKit's own drop first: it clears its drop state (left behind, the next row move raised inside AppKit) and asks
    /// the list (`acceptDrop`) when its last check allowed the drop.
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        super.performDragOperation(sender) || onDrop?(sender) == true
    }

    /// AppKit asks where a drop goes only when its own guess changes; the list's place follows the pointer, so it is
    /// asked as a drag enters and on every move.
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let operation = super.draggingEntered(sender)
        return onDragMoved?(sender) ?? operation
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let operation = super.draggingUpdated(sender)
        return onDragMoved?(sender) ?? operation
    }

    override func frameOfOutlineCell(atRow row: Int) -> NSRect { .zero }  // no disclosure triangles: headers have chevrons
    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool { true }
}

/// A row's background: a piece of its group's card in Cards style.
final class OutlineRowView: NSTableRowView {
    enum CardPiece { case top, middle, bottom, whole }
    var card: (piece: CardPiece, fill: NSColor)? { didSet { needsDisplay = true } }
    /// The icon sidebar's tile column (start, width): the card sits behind it only.
    var cardColumn: (start: CGFloat, width: CGFloat)? { didSet { needsDisplay = true } }
    /// The full sidebar's margins: its list spans them, its rows (and cards) sit inside them.
    var margin: CGFloat = 0 { didSet { if margin != oldValue { needsDisplay = true } } }
    private var area: NSRect {
        guard let cardColumn else { return bounds.insetBy(dx: margin, dy: 0) }
        return NSRect(x: cardColumn.start, y: bounds.minY, width: cardColumn.width, height: bounds.height)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func drawBackground(in dirtyRect: NSRect) {
        guard let card else { return }
        // A row view also holds the gap between rows (half above its row, half below): a card's ends stop at the row, so
        // two shut groups' cards stay apart, and its middle fills the gaps, so an open group's card is one surface.
        let half = ((enclosingScrollView?.documentView as? NSTableView)?.intercellSpacing.height ?? 0) / 2
        let row = area.insetBy(dx: 0, dy: half)
        // A tab's corner (`Radius.row`): the group's pill is the card's top and takes the same one.
        let radius = Radius.row
        var rect = area
        switch card.piece {
        case .top: rect = row; rect.size.height += half + radius; if !isFlipped { rect.origin.y -= half + radius }
        case .bottom: rect = row; rect.size.height += half + radius; if isFlipped { rect.origin.y -= half + radius }
        case .middle: break
        case .whole: rect = row
        }
        NSBezierPath(rect: area).addClip()
        let path = card.piece == .middle ? NSBezierPath(rect: rect) : NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        card.fill.setFill()
        path.fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {}
    /// AppKit draws a line under a group-style row (the essentials' row, which floats): the gap under the grid holds the
    /// groups' bar instead, so no line.
    override func drawSeparator(in dirtyRect: NSRect) {}
}

/// A reusable cell hosting a row's SwiftUI view. It lets the outline have clicks and drags on the row's body, and the
/// row its own controls at the trailing end, right clicks (its menu) and middle clicks.
final class OutlineHostingCell: NSTableCellView {
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    var kind: SidebarOutline.Row.Kind = .divider
    /// Icon sidebar tiles: the tile's body is the outline's (select, drag); its sound badge at the corner is its own.
    var railInset: CGFloat?
    var namedRail = false
    /// The Chats row's room above its card, read when it is hit (`ChatsLayout.lead`): it changes with the section's place.
    var chatsLead: () -> CGFloat = { 0 }
    /// The Agents group's header: its Hide button at the trailing end is its own, as a tab's close button is.
    var hasTrailingControl = false
    /// A group header's New Tab in Group plus: how far it sits from the row's trailing edge (`OutlineGroupHeader.plusSpan`).
    var groupPlus: () -> ClosedRange<CGFloat>? = { nil }
    var root: AnyView = AnyView(EmptyView()) { didSet { host.rootView = root } }
    /// How far the row sits in from the cell's edges for its place in the list (a group's card, a folder's indent).
    var insets: (leading: CGFloat, trailing: CGFloat) = (0, 0) { didSet { if insets != oldValue { needsLayout = true } } }

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        host.frame = NSRect(x: insets.leading, y: 0, width: max(0, bounds.width - insets.leading - insets.trailing), height: bounds.height)
        #if DEBUG
        noteFit()
        #endif
    }

    #if DEBUG
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        noteFit()
    }

    /// Checks: the row's content measured on its own at the row's width (the row's host has no size of its own), so a
    /// row shorter than what it holds is reported (`LayoutChecks.cutRows`).
    private static let measure = NSHostingView(rootView: AnyView(EmptyView()))
    private func noteFit() {
        guard window != nil, host.bounds.width > 0 else { return LayoutChecks.noteRow(self, "", needs: 0, has: 0) }
        Self.measure.rootView = AnyView(root.frame(width: host.bounds.width))
        LayoutChecks.noteRow(self, "\(kind)", needs: Self.measure.fittingSize.height, has: bounds.height)
        Self.measure.rootView = AnyView(EmptyView())
    }
    #endif

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        let event = NSApp.currentEvent?.type
        // Right and middle clicks always go to the row (menus, close); split rows handle their own chips.
        if event == .rightMouseDown || event == .otherMouseDown || event == .otherMouseUp { return hit }
        if let railInset {
            let local = convert(point, from: superview)
            let yFromTop = isFlipped ? local.y : bounds.height - local.y
            if case .tabs(let ids) = kind {
                if namedRail {
                    if local.x > bounds.width - railInset - 64 { return hit }
                } else {
                    // Bottom-trailing audio badge.
                    if yFromTop > bounds.height - 16 && local.x > railInset + 22 { return hit }
                    // Top-leading Separate Tabs badge on split pairs.
                    if ids.count > 1 && yFromTop >= 0 && yFromTop < 16 && local.x >= railInset && local.x <= railInset + 16 { return hit }
                    // Top-trailing Close Tab badge on each tab tile (single or split pane).
                    let step = SidebarRail.splitTileHeight + SidebarRail.splitTileGap
                    for index in 0..<max(1, ids.count) {
                        let paneY = yFromTop - CGFloat(index) * step
                        if paneY >= 0 && paneY < 16 && local.x >= railInset + 20 && local.x <= railInset + 36 { return hit }
                    }
                }
            }
            if namedRail, hasTrailingControl, local.x > bounds.width - railInset - 60 { return hit }
            // The Chats section: its header is the list's (fold, move), its tiles their own.
            if case .chats = kind {
                let header = isFlipped ? local.y < ChatsLayout.railTile : local.y > bounds.height - ChatsLayout.railTile
                return header ? nil : hit
            }
            if case .divider = kind { return hit }
            return nil
        }
        if case .tabs(let ids) = kind, ids.count > 1 { return hit }
        // The essentials: their band is the list's (a drop above them), the grid its own.
        if case .essentials = kind {
            let local = convert(point, from: superview)
            let band = isFlipped ? local.y < SidebarEssentials.band : local.y > bounds.height - SidebarEssentials.band
            return band ? nil : hit
        }
        if case .chats = kind {
            let local = convert(point, from: superview)
            let top = chatsLead() + ChatsLayout.header
            let header = isFlipped ? local.y < top : local.y > bounds.height - top
            // The header's New Chat button, at its trailing end, is the row's own.
            return header && local.x <= bounds.width - insets.trailing - ChatsLayout.header ? nil : hit
        }
        // The row's own controls live at its trailing end (close, mute, camera, the group's count).
        let local = convert(point, from: superview)
        if case .tabs = kind, local.x > bounds.width - insets.trailing - 60 { return hit }
        if case .group = kind, hasTrailingControl, local.x > bounds.width - insets.trailing - 60 { return hit }
        if case .group = kind, let span = groupPlus(), span.contains(bounds.width - insets.trailing - local.x) { return hit }
        return nil
    }
}

/// A tab row as the sidebar draws it.
struct OutlineTabRow: View {
    let id: String
    let state: BrowserState
    let chrome: ChromeModel
    let colors: Palette
    weak var commands: BrowserCommands?
    var namedRail = false

    var body: some View {
        if let tab = state.tab(id) {
            TabRowView(tab: tab, isActive: tab.id == state.activeTabID,
                       isInSplit: namedRail && state.splitGroup(of: id) != nil,
                       colors: colors, commands: commands, namedRail: namedRail)
                .tabSelectionTint(chrome.selectedTabIDs.contains(tab.id), colors: colors)
                .tabNumber(tab.id, state: state, chrome: chrome, colors: colors, padding: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 8))
                .contextMenu { TabContextMenu(tab: tab, state: state, commands: commands) }
                .onMiddleClick { withAnimation(.ikago) { commands?.closeTab(tab.id) } }
                .travellingWithDrag(tab.id, chrome: chrome)
                .recordLayout("sidebar-tab-\(tab.id)", enabled: !namedRail)
        }
    }
}

struct OutlineSplitRow: View {
    let ids: [String]
    let state: BrowserState
    let chrome: ChromeModel
    let colors: Palette
    weak var commands: BrowserCommands?

    var body: some View {
        let tabs = ids.compactMap(state.tab)
        if !tabs.isEmpty {
            SplitGroupRow(tabs: tabs, state: state, chrome: chrome, colors: colors, commands: commands, dropsHere: false)
        }
    }
}

/// A group's header: the group's icon where favicons sit, its name, the chevron, and its count; a click (on the outline)
/// opens or shuts it.
struct OutlineGroupHeader: View {
    let id: String
    let state: BrowserState
    let chrome: ChromeModel
    let colors: Palette
    weak var commands: BrowserCommands?
    var namedRail = false

    var body: some View {
        if let folder = state.folders.first(where: { $0.id == id }) {
            let members = state.tabs(inSubtree: folder)
            // A group inside another has no color pill.
            let nested = folder.parentID.map { parent in state.folders.contains { $0.id == parent } } ?? false
            let pill = state.groupLabelStyle == .colorPill && !nested
            // Card style: the header is the card's first row, its name in the ink, no surface of its own.
            let plain = state.groupLabelStyle == .card
            let agents = folder.role == .agents
            let lead = OutlineGroupHeaderLead(folder: folder, members: members, colors: colors, namedRail: namedRail,
                                              pill: pill, plain: plain, agents: agents)
            OutlineGroupHeaderHoverContainer(folder: folder, members: members, state: state, chrome: chrome,
                                             colors: colors, commands: commands, namedRail: namedRail,
                                             pill: pill, agents: agents, lead: lead)
        }
    }

    /// Where the plus sits, measured from the header's trailing edge: after the trailing padding, and in the color-pill
    /// style after the chevron too. Presses there go to the plus, not the outline (`OutlineHostingCell.groupPlus`).
    static func plusSpan(of id: String, state: BrowserState) -> ClosedRange<CGFloat>? {
        guard let folder = state.folders.first(where: { $0.id == id }), GroupNewTabButton.applies(to: folder), folder.isOpen
        else { return nil }
        let nested = folder.parentID.map { parent in state.folders.contains { $0.id == parent } } ?? false
        let start: CGFloat = 10 + (state.groupLabelStyle == .colorPill && !nested ? 12 + 9 : 0)
        return start...(start + AgentsHideButton.sidebarSize)
    }
}

/// A group header's icon and title: isolated from hover state so sweeping across rows never re-evaluates `fadeTruncated`.
private struct OutlineGroupHeaderLead: View {
    let folder: TabFolder
    let members: [TabItem]
    let colors: Palette
    let namedRail: Bool
    let pill: Bool
    let plain: Bool
    let agents: Bool

    var body: some View {
        HStack(spacing: 9) {
            if agents {
                AgentsGroupGlyph(members: members, colors: colors).recordLayout("folder-icon-symbol-\(folder.id)")
                    .frame(width: namedRail ? 36 : nil)
                    .padding(.trailing, namedRail ? -9 : 0)
            } else {
                FolderIcon(folder: folder, colors: colors, size: 13).frame(width: namedRail ? 36 : 16, height: 16)
                    .recordLayout("folder-icon-symbol-\(folder.id)")
                    .padding(.trailing, namedRail ? -9 : 0)
            }
            Text(folder.name).fadeTruncated().font(.system(size: 13, weight: plain ? .medium : .semibold))
                .foregroundStyle(agents ? AgentsLook.ink(colors) : colors.text)
        }
    }
}

private struct OutlineGroupHeaderHoverContainer<Lead: View>: View {
    let folder: TabFolder
    let members: [TabItem]
    let state: BrowserState
    let chrome: ChromeModel
    let colors: Palette
    weak var commands: BrowserCommands?
    let namedRail: Bool
    let pill: Bool
    let agents: Bool
    let lead: Lead
    @State private var hovering = false

    var body: some View {
        let containsActive = members.contains { $0.id == state.activeTabID }
        let sleeping = TabItem.allAsleep(members, activeID: state.activeTabID)
        let tint = AnyShapeStyle(folder.color ?? colors.tertiary)
        // A tab's corner. A pill is also the top of its group's card (`OutlineRowView`), which takes the same one, or
        // the card would show past the pill's corners.
        let radius = Radius.row
        HStack(spacing: 5) {
            lead
            if !pill { chevron(open: folder.isOpen).padding(.top, 1) }
            Spacer(minLength: 4)
            if agents {
                // The shut group's icons and count give way to Hide while the pointer is over the header.
                let hides = AgentsHideButton.shows(hovering: hovering)
                ZStack(alignment: .trailing) {
                    AgentsGroupAccessory(members: members, open: folder.isOpen, colors: colors).opacity(hides ? 0 : 1)
                    if hides {
                        AgentsHideButton(state: state, colors: colors).transition(.opacity.combined(with: .scale(scale: 0.7)))
                    }
                }
                .frame(minWidth: AgentsHideButton.sidebarSize, alignment: .trailing)
            }
            if GroupNewTabButton.applies(to: folder) && folder.isOpen && GroupNewTabButton.shows(hovering: hovering) && !namedRail {
                GroupNewTabButton(folder: folder, ink: colors.text, commands: commands)
                    .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
            LiveFolderMarks(folder: folder, state: state, colors: colors)
            if pill { chevron(open: folder.isOpen).frame(width: 12) }
        }
        .padding(.leading, namedRail ? 0 : 10)
        .padding(.trailing, 10)
        .frame(maxHeight: .infinity)
        .background {
            if agents {
                // Translucent; while an agent uses the group the rainbow glows behind it, inset to leave the glow room.
                AgentsBackdrop(colors: colors, radius: radius, active: AgentActivity.shared.isUsing(members), insets: true)
            } else if pill {
                let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                shape.fill(tint.opacity(colors.isDark ? 0.18 : 0.12))
                    .overlay(alignment: .leading) { if state.groupsShowColorEdge { Rectangle().fill(tint).frame(width: 3) } }
                    .clipShape(shape)
            }
        }
        .opacity(sleeping && !hovering ? 0.5 : 1)
        .background {
            TabSelectionHighlight(shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                                  active: containsActive && !folder.isOpen, colors: colors)
            if hovering && !(containsActive && !folder.isOpen) {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(colors.hover)
            }
        }
        .contentShape(Rectangle())
        .sidebarHover($hovering)
        .animation(.ikagoQuick, value: hovering)
        .contextMenu { FolderContextMenu(folder: folder, state: state, commands: commands) }
        .recordLayout("sidebar-folder-\(folder.id)", enabled: !namedRail)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(folder.name)
        .accessibilityValue(folder.disclosureValue(count: members.count) + unreadSpoken(in: folder))
        .help(folder.live == nil ? "" : state.liveFolders.help(for: folder.id))
        .accessibilityActions {
            if agents { Button("Hide Agents Group") { withAnimation(.ikago) { state.hideAgentsFolder() } } }
        }
    }

    private func unreadSpoken(in folder: TabFolder) -> String {
        let unread = state.unreadCount(in: folder)
        return unread > 0 ? ", \(unread) unread" : ""
    }

    private func chevron(open: Bool) -> some View {
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            .rotationEffect(.degrees(open ? 0 : -90))
            .foregroundStyle(hovering ? colors.secondary : colors.tertiary)
    }
}

/// The line between the block and the tabs, and New Tab under it: a quiet row (its plus and name, a fill on hover). It is a row like the tabs (their height, the list's 2 pt under it), with 8 pt either side of the line.
/// While the Space's groups are hidden, the line says so in its middle ("3 groups hidden") for a moment after hiding,
/// then while the pointer is over it; a click there shows the groups.
struct OutlineNewTabRow: View {
    let state: BrowserState
    let colors: Palette
    /// Off, only the line shows (`SidebarOutlineList.keepsLine`).
    var showsNewTab = true
    let action: () -> Void
    @State private var lineHovering = false
    /// The groups were hidden a moment ago: the line says so before the note fades.
    @State private var justHidden = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 8 pt either side of the line, then the row at a tab row's height.
    static let height: CGFloat = 8 + 1 + 8 + 34
    /// The line's band at the top: a click there shows hidden groups; only the row under it opens a new tab.
    static let lineBand: CGFloat = 8 + 1 + 8

    var body: some View {
        VStack(spacing: 0) {
            line.frame(height: Self.lineBand).padding(.horizontal, 10)
            if showsNewTab { SidebarNewTabLabel(colors: colors) }
        }
    }

    private var hiddenGroups: Int { state.hidesSpaceGroups ? state.listedFolders.count : 0 }

    @ViewBuilder private var line: some View {
        let count = hiddenGroups
        let rule = Rectangle().fill(colors.separator).frame(height: 1)
        if count == 0 {
            rule
        } else {
            let label = count == 1 ? "1 group hidden" : "\(count) groups hidden"
            let shown = lineHovering || justHidden
            // The list takes the click (`SidebarOutlineController.clicked`): views in its rows see no presses.
            HStack(spacing: shown ? 8 : 0) {
                rule
                if shown {
                    Text(label).font(.system(size: 10.5, weight: .semibold)).fixedSize()
                        .foregroundStyle(lineHovering ? colors.secondary : colors.tertiary)
                        .transition(.opacity)
                }
                rule
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .sidebarHover($lineHovering)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { withAnimation(reduceMotion ? nil : .ikago) { state.setSpaceGroupsHidden(false) } }
            .recordLayout("show-hidden-groups")
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: shown)
            .help("Show Groups")
            .accessibilityLabel(label)
            .accessibilityHint("Shows the groups")
            .task(id: count) {
                justHidden = true
                try? await Task.sleep(for: .seconds(1.2))
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) { justHidden = false }
            }
        }
    }
}

struct SidebarNewTabLabel: View {
    let colors: Palette
    var namedRail = false
    @State private var hovering = false

    var body: some View {
        HStack(spacing: namedRail ? 0 : 8) {
            Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).frame(width: namedRail ? 36 : 16)
            Text("New Tab")
            Spacer()
        }
        .font(.system(size: 13))
        .foregroundStyle(hovering ? colors.text : colors.secondary)
        .padding(.leading, namedRail ? 0 : 10)
        .padding(.trailing, 10)
        .frame(height: namedRail ? 32 : 34)
        .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(hovering ? colors.hover : .clear))
        .contentShape(Rectangle())
        .sidebarHover($hovering)
        .animation(.ikagoQuick, value: hovering)
        .help("New Tab (⌘T)")
    }
}
