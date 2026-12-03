import SwiftUI

/// A folder or a bookmark in a list or a grid of bookmarks.
enum BookmarkItem: Hashable {
    case folder(String)
    case bookmark(String)

    var id: String {
        switch self { case .folder(let id), .bookmark(let id): id }
    }
    var isFolder: Bool { if case .folder = self { true } else { false } }
}

/// Moving a folder's bookmarks and folders around in place, on Ikago Home's grid and the Bookmarks page's list.
///
/// The dragged item itself follows the pointer, and the others of its kind slide into the places they would take, so
/// the list always shows where it lands. Held over a folder it goes into it (the folder lights up); a dragged folder
/// goes into another from its middle and beside it from its edges. Held over the way back up (`bookmarkReorderUp`), it
/// moves up a level. Near the scroll view's edges the page scrolls. Nothing is saved until it is let go.
///
/// The page names a coordinate space for its items (`bookmarkReorderSpace`) and marks each item
/// (`bookmarkReorder`). Items keep their layout while dragging and move by offsets only, so their places, measured once
/// when the drag starts, stay true and the pointer's place maps straight to a slot.
@MainActor @Observable
final class BookmarkReorder {
    enum Layout { case grid, list }

    /// What letting go now would do.
    enum Target: Equatable {
        case order
        case into(String)
        case up
    }

    nonisolated static let space = "bookmark-reorder"

    let layout: Layout
    let autoscroll = DragAutoscroll()

    init(layout: Layout) { self.layout = layout }

    // The list as shown, kept by `bookmarkReorderSpace`. Not observed: measuring never redraws the page.
    @ObservationIgnored fileprivate(set) weak var state: BrowserState?
    @ObservationIgnored fileprivate(set) var items: [BookmarkItem] = []
    @ObservationIgnored fileprivate(set) var folderID: String?
    /// The way up: the parent folder (nil: the top level), or none at the top.
    @ObservationIgnored fileprivate(set) var parent: String??
    /// Items may change places (not in search results, whose rows come from many folders).
    @ObservationIgnored fileprivate(set) var reorders = true
    /// The first item past the ones shown (a long list shows only its start), so a drop at the end of what shows lands
    /// before it rather than after everything.
    @ObservationIgnored fileprivate(set) var following: BookmarkItem?
    @ObservationIgnored fileprivate var frames: [BookmarkItem: CGRect] = [:]
    @ObservationIgnored fileprivate var upFrame: CGRect?
    /// Where the list's space starts below the top of the scroll view's visible area.
    @ObservationIgnored fileprivate var visibleTop: CGFloat = 0

    /// The item being dragged, drawn `lift` away from its place.
    private(set) var dragging: BookmarkItem?
    private(set) var lift: CGSize = .zero
    /// How far the other items are drawn from their places, to show the order letting go would make.
    private(set) var shifts: [BookmarkItem: CGSize] = [:]
    private(set) var target: Target = .order
    /// Let go over a folder or the way up: the dragged item shrinks into it before it leaves the list.
    private(set) var landing = false

    // The drag, from its start.
    @ObservationIgnored private var start: CGPoint = .zero
    @ObservationIgnored private var pointer: CGPoint = .zero
    /// The dragged item's kind in order, the places they had, and the order letting go would make.
    @ObservationIgnored private var group: [BookmarkItem] = []
    @ObservationIgnored private var slots: [CGRect] = []
    @ObservationIgnored private var order: [BookmarkItem] = []

    @ObservationIgnored var reduceMotion = false
    private var motion: Animation? { reduceMotion ? nil : .ikago }

    // MARK: Dragging

    func begin(_ item: BookmarkItem, at point: CGPoint) {
        guard dragging == nil, !landing else { return }
        let kind = items.filter { $0.isFolder == item.isFolder }
        let places = kind.compactMap { frames[$0] }
        guard kind.contains(item), places.count == kind.count else { return }
        group = kind; slots = places; order = kind
        start = point; pointer = point
        shifts = [:]; target = .order; lift = .zero
        dragging = item
    }

    /// The pointer moved to `point`, in the list's space.
    func move(to point: CGPoint) {
        guard dragging != nil, !landing else { return }
        pointer = point
        update()
        autoscroll.follow(visibleTop + point.y) { [weak self] delta in
            self?.pointer.y += delta
            self?.update()
        }
    }

    /// Let go: saves the order shown, or moves the item into the folder or up a level.
    func end() {
        autoscroll.stop()
        guard let dragging, !landing else { return }
        switch target {
        case .order:
            guard reorders, order != group, let index = order.firstIndex(of: dragging) else { return settle() }
            let next = order.dropFirst(index + 1).first ?? following
            withAnimation(motion) {
                place(dragging, in: folderID, before: next)
                reset()
            }
        case .into(let folder):
            land(on: frames[.folder(folder)].map { $0.offsetBy(dx: shifts[.folder(folder)]?.width ?? 0, dy: shifts[.folder(folder)]?.height ?? 0) }) {
                self.place(dragging, in: folder)
            }
        case .up:
            guard let parent else { return settle() }
            land(on: upFrame) { self.place(dragging, in: parent) }
        }
    }

    /// Puts everything back where it was (the page changed under the drag, or it was let go where it started).
    func cancel() {
        autoscroll.stop()
        guard dragging != nil else { return }
        settle()
    }

    /// For VoiceOver and the keyboard: moves `item` one place earlier or later among its kind.
    func step(_ item: BookmarkItem, by offset: Int) {
        let kind = items.filter { $0.isFolder == item.isFolder }
        guard reorders, let index = kind.firstIndex(of: item) else { return }
        var moved = kind
        moved.remove(at: index)
        let to = min(max(index + offset, 0), moved.count)
        moved.insert(item, at: to)
        withAnimation(motion) { place(item, in: folderID, before: moved.dropFirst(to + 1).first ?? following) }
    }

    private func settle() {
        withAnimation(motion) { reset() }
    }

    private func reset() {
        dragging = nil
        lift = .zero
        shifts = [:]
        target = .order
        landing = false
    }

    /// Shrinks the dragged item into `frame`'s middle, then saves.
    private func land(on frame: CGRect?, then save: @escaping () -> Void) {
        guard let dragging, let from = frames[dragging], let frame, motion != nil else {
            save(); reset(); return
        }
        withAnimation(motion) {
            landing = true
            lift = CGSize(width: frame.midX - from.midX, height: frame.midY - from.midY)
        } completion: { [self] in
            withAnimation(motion) {
                save()
                reset()
            }
        }
    }

    private func place(_ item: BookmarkItem, in folder: String?, before next: BookmarkItem? = nil) {
        switch item {
        case .bookmark(let id): state?.placeBookmark(id, in: folder, before: next?.id)
        case .folder(let id): state?.placeBookmarkFolder(id, in: folder, before: next?.id)
        }
    }

    // MARK: Where it lands

    private func update() {
        guard let dragging else { return }
        lift = CGSize(width: pointer.x - start.x, height: pointer.y - start.y)
        let now = target(at: pointer, for: dragging)
        // Over a folder or the way up, the others hold still, so the folder under the pointer stays put.
        if now == .order, reorders {
            let proposed = proposal(at: pointer, for: dragging)
            if proposed != order {
                order = proposed
                shifts = places(for: proposed, dragging: dragging)
            }
        }
        if now != target { target = now }
    }

    private func target(at point: CGPoint, for item: BookmarkItem) -> Target {
        if parent != nil, let upFrame, upFrame.insetBy(dx: -6, dy: -6).contains(point) { return .up }
        for case .folder(let id) in items where id != item.id {
            guard let place = frames[.folder(id)] else { continue }
            let shift = shifts[.folder(id)] ?? .zero
            var frame = place.offsetBy(dx: shift.width, dy: shift.height)
            // A bookmark goes into a folder anywhere over it; a folder only from its middle, since its edges make room
            // beside it.
            if item.isFolder {
                frame = frame.insetBy(dx: layout == .grid ? frame.width * 0.22 : 0, dy: frame.height * 0.25)
            }
            if frame.contains(point) { return .into(id) }
        }
        return .order
    }

    /// The order with the dragged item in the place under the pointer: the nearest row first, then the nearest place
    /// in it, so the empty end of a grid's last row means last rather than a place in the row above.
    private func proposal(at point: CGPoint, for item: BookmarkItem) -> [BookmarkItem] {
        guard let from = group.firstIndex(of: item),
              let row = slots.map({ abs($0.midY - point.y) }).min() else { return order }
        let inRow = slots.indices.filter { abs(slots[$0].midY - point.y) - row < 1 }
        let to = inRow.min { abs(slots[$0].midX - point.x) < abs(slots[$1].midX - point.x) } ?? from
        var proposed = group
        proposed.remove(at: from)
        proposed.insert(item, at: to)
        return proposed
    }

    /// How far each item moves to take its place in `proposed`. Tiles of one row share their top and differ in width,
    /// so a place is its top middle.
    private func places(for proposed: [BookmarkItem], dragging: BookmarkItem) -> [BookmarkItem: CGSize] {
        var result: [BookmarkItem: CGSize] = [:]
        for (to, item) in proposed.enumerated() where item != dragging {
            guard let from = group.firstIndex(of: item), from != to else { continue }
            result[item] = CGSize(width: slots[to].midX - slots[from].midX, height: slots[to].minY - slots[from].minY)
        }
        return result
    }

    #if DEBUG
    /// The newest list on screen, for the test driver.
    static weak var latest: BookmarkReorder?
    /// Where `item` is in the list's space, for the test driver.
    func frame(of item: BookmarkItem) -> CGRect? { frames[item] }
    #endif
}

extension View {
    /// The list or grid that `reorder` moves things in: `items` in the order shown, in `folderID` (nil: the Bookmarks
    /// Bar), with the way up to `parent` (none at the top). Put it on a view that holds the items and the way up.
    func bookmarkReorderSpace(_ reorder: BookmarkReorder, state: BrowserState, folderID: String?, items: [BookmarkItem],
                              following: BookmarkItem? = nil, parent: String??, reorders: Bool = true) -> some View {
        modifier(BookmarkReorderSpace(reorder: reorder, state: state, folderID: folderID, items: items,
                                      following: following, parent: parent, reorders: reorders))
    }

    /// One item that can be dragged to a new place. `lifted` is drawn under a dragged row (a list's rows have no
    /// surface of their own); `radius` rounds it and a folder's light when something is held over it.
    func bookmarkReorder(_ item: BookmarkItem, in reorder: BookmarkReorder, radius: CGFloat, color: Color, lifted: Color? = nil) -> some View {
        modifier(BookmarkReorderItem(item: item, reorder: reorder, radius: radius, color: color, lifted: lifted))
    }

    /// The way up a level (a Back button, a heading): an item let go over it moves to the parent folder.
    func bookmarkReorderUp(_ reorder: BookmarkReorder, color: Color) -> some View {
        modifier(BookmarkReorderUp(reorder: reorder, color: color))
    }
}

/// Where something dropped will go: a soft fill and a ring in the accent colour.
struct BookmarkDropHighlight: View {
    let radius: CGFloat
    let color: Color
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(color.opacity(0.14)).overlay(shape.strokeBorder(color.opacity(0.9), lineWidth: 1.5))
            .allowsHitTesting(false)
    }
}

private struct BookmarkReorderSpace: ViewModifier {
    let reorder: BookmarkReorder
    let state: BrowserState
    let folderID: String?
    let items: [BookmarkItem]
    let following: BookmarkItem?
    let parent: String??
    let reorders: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .coordinateSpace(.named(BookmarkReorder.space))
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView(axis: .vertical)).minY } action: { reorder.visibleTop = $0 }
            .onChange(of: Snapshot(items: items, folderID: folderID, following: following, parent: parent, reorders: reorders), initial: true) { _, now in
                // The list changed under a drag (another window, a sync): the places it measured no longer hold.
                if reorder.items != now.items || reorder.folderID != now.folderID { reorder.cancel() }
                reorder.state = state
                reorder.items = now.items
                reorder.folderID = now.folderID
                reorder.following = now.following
                reorder.parent = now.parent
                reorder.reorders = now.reorders
            }
            .onChange(of: reduceMotion, initial: true) { reorder.reduceMotion = reduceMotion }
            .onAppear {
                #if DEBUG
                BookmarkReorder.latest = reorder
                #endif
            }
            .onDisappear { reorder.cancel() }
    }

    struct Snapshot: Equatable {
        let items: [BookmarkItem]
        let folderID: String?
        let following: BookmarkItem?
        let parent: String??
        let reorders: Bool
    }
}

private struct BookmarkReorderItem: ViewModifier {
    let item: BookmarkItem
    let reorder: BookmarkReorder
    let radius: CGFloat
    let color: Color
    let lifted: Color?

    func body(content: Content) -> some View {
        let dragged = reorder.dragging == item
        let landing = dragged && reorder.landing
        let offset = dragged ? reorder.lift : reorder.shifts[item] ?? .zero
        let into = item.isFolder && reorder.target == .into(item.id)
        let aimed = dragged && reorder.target != .order
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                if let lifted, dragged {
                    shape.fill(lifted).overlay(shape.fill(color.opacity(0.06)))
                        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
                        .transition(.opacity)
                }
            }
            .overlay { if into { BookmarkDropHighlight(radius: radius, color: color).transition(.opacity) } }
            // Held over a folder or the way up, the dragged item draws back so what it goes into shows under it.
            .scaleEffect(landing ? 0.3 : dragged ? (aimed ? 0.8 : lifted == nil ? 1.08 : 1.015) : into ? 1.05 : 1)
            .opacity(landing ? 0 : dragged && aimed ? 0.8 : 1)
            .offset(offset)
            .zIndex(dragged ? 1 : 0)
            // The dragged item stays under the pointer; the rest glide. Letting go animates it into place.
            .animation(dragged && !landing ? nil : .ikago, value: offset)
            .animation(.ikagoQuick, value: into)
            .animation(.ikagoQuick, value: dragged)
            .animation(.ikagoQuick, value: aimed)
            // Measured outside the offset: an item's place in the list, not where it is drawn.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(BookmarkReorder.space)) } action: { reorder.frames[item] = $0 }
            .highPriorityGesture(drag)
            .accessibilityAction(named: "Move Earlier") { reorder.step(item, by: -1) }
            .accessibilityAction(named: "Move Later") { reorder.step(item, by: 1) }
    }

    /// In the list's space, so the item's own movement never feeds back into where the pointer is.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(BookmarkReorder.space))
            .onChanged { value in
                if reorder.dragging == nil { reorder.begin(item, at: value.startLocation) }
                if reorder.dragging == item { reorder.move(to: value.location) }
            }
            .onEnded { _ in if reorder.dragging == item { reorder.end() } }
    }
}

private struct BookmarkReorderUp: ViewModifier {
    let reorder: BookmarkReorder
    let color: Color

    func body(content: Content) -> some View {
        let over = reorder.target == .up
        content
            .background { if over { Capsule().fill(color.opacity(0.18)).padding(-2).transition(.opacity) } }
            .scaleEffect(over ? 1.06 : 1)
            .animation(.ikagoQuick, value: over)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(BookmarkReorder.space)) } action: { reorder.upFrame = $0 }
            .onDisappear { reorder.upFrame = nil }
    }
}
