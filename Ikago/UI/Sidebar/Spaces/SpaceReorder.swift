import SwiftUI

/// A Space icon being dragged along its row or column to a new place in the Spaces' order.
struct SpaceDrag: Equatable {
    let id: UUID
    let from: Int
    var translation: CGFloat = 0

    /// Where the icon would land if let go now among icons of these lengths (spacing included): the place whose slot is
    /// nearest its center.
    func target(extents: [CGFloat]) -> Int {
        guard extents.indices.contains(from) else { return from }
        let size = extents[from]
        let center = extents[..<from].reduce(0, +) + size / 2 + translation
        let others = extents.enumerated().filter { $0.offset != from }.map(\.element)
        var best = from, distance = CGFloat.infinity
        for place in 0...others.count {
            let slot = others[..<place].reduce(0, +) + size / 2
            if abs(slot - center) < distance { best = place; distance = abs(slot - center) }
        }
        return best
    }
}

extension View {
    /// Lets the Space at `index` be dragged to a new place among `count` icons `step` points apart along `axis`. The
    /// dragged icon follows the pointer and the others make room; the order changes once, when it is let go. A click
    /// without a drag still switches Space, and tabs can still be dropped on the icon.
    func spaceReorder(_ space: UUID, index: Int, count: Int, axis: Axis, step: CGFloat,
                      drag: Binding<SpaceDrag?>, state: BrowserState) -> some View {
        spaceReorder(space, index: index, extents: Array(repeating: step, count: count), axis: axis, drag: drag, state: state)
    }

    /// The same for icons of different sizes: `extents` is each icon's length along `axis` with its spacing (the Space
    /// dots' collapsed Spaces are shorter than the current one).
    func spaceReorder(_ space: UUID, index: Int, extents: [CGFloat], axis: Axis,
                      drag: Binding<SpaceDrag?>, state: BrowserState) -> some View {
        modifier(SpaceReorder(id: space, index: index, extents: extents, axis: axis, drag: drag, state: state))
    }
}

private struct SpaceReorder: ViewModifier {
    let id: UUID
    let index: Int
    let extents: [CGFloat]
    let axis: Axis
    @Binding var drag: SpaceDrag?
    let state: BrowserState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var count: Int { extents.count }

    private func target(of drag: SpaceDrag) -> Int { drag.target(extents: extents) }

    /// How far this icon sits from its place: the dragged one under the pointer, the ones it passed by its own length.
    private var shift: CGFloat {
        guard let drag, extents.indices.contains(drag.from) else { return 0 }
        let size = extents[drag.from]
        if drag.id == id {
            let before = extents[..<drag.from].reduce(0, +), after = extents[(drag.from + 1)...].reduce(0, +)
            return min(max(drag.translation, -before), after)
        }
        let to = target(of: drag)
        if drag.from < index && index <= to { return -size }
        if to <= index && index < drag.from { return size }
        return 0
    }

    func body(content: Content) -> some View {
        let dragged = drag?.id == id
        content
            .scaleEffect(dragged ? 1.1 : 1)
            .offset(x: axis == .horizontal ? shift : 0, y: axis == .vertical ? shift : 0)
            .zIndex(dragged ? 1 : 0)
            .animation(reduceMotion || dragged ? nil : .ikagoQuick, value: shift)
            .highPriorityGesture(gesture, including: count > 1 ? .all : .subviews)
            .accessibilityAction(named: axis == .horizontal ? "Move Left" : "Move Up") { move(by: -1) }
            .accessibilityAction(named: axis == .horizontal ? "Move Right" : "Move Down") { move(by: 1) }
    }

    /// Global coordinates, so the icon's own movement never feeds back into the translation.
    private var gesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                let distance = axis == .horizontal ? value.translation.width : value.translation.height
                if drag?.id != id { drag = SpaceDrag(id: id, from: index) }
                drag?.translation = distance
            }
            .onEnded { _ in
                guard let current = drag, current.id == id else { return }
                // The icon's place and its offset change in one animation, so it glides from under the pointer into its slot.
                withAnimation(reduceMotion ? nil : .ikagoQuick) {
                    state.moveSpace(id, to: target(of: current))
                    drag = nil
                }
            }
    }

    private func move(by offset: Int) {
        withAnimation(reduceMotion ? nil : .ikagoQuick) { state.moveSpace(id, to: index + offset) }
    }
}
