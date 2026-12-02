import SwiftUI

/// A Space icon being dragged along its row or column to a new place in the Spaces' order.
struct SpaceDrag: Equatable {
    let id: UUID
    let from: Int
    var translation: CGFloat = 0
}

extension View {
    /// Lets the Space at `index` be dragged to a new place among `count` icons `step` points apart along `axis`. The
    /// dragged icon follows the pointer and the others make room; the order changes once, when it is let go. A click
    /// without a drag still switches Space, and tabs can still be dropped on the icon.
    func spaceReorder(_ space: UUID, index: Int, count: Int, axis: Axis, step: CGFloat,
                      drag: Binding<SpaceDrag?>, state: BrowserState) -> some View {
        modifier(SpaceReorder(id: space, index: index, count: count, axis: axis, step: step, drag: drag, state: state))
    }
}

private struct SpaceReorder: ViewModifier {
    let id: UUID
    let index: Int
    let count: Int
    let axis: Axis
    let step: CGFloat
    @Binding var drag: SpaceDrag?
    let state: BrowserState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Where the dragged icon would land if let go now.
    private func target(of drag: SpaceDrag) -> Int {
        min(max(drag.from + Int((drag.translation / step).rounded()), 0), count - 1)
    }

    /// How far this icon sits from its place: the dragged one under the pointer, the ones it passed by one step.
    private var shift: CGFloat {
        guard let drag else { return 0 }
        if drag.id == id {
            return min(max(drag.translation, -CGFloat(drag.from) * step), CGFloat(count - 1 - drag.from) * step)
        }
        let to = target(of: drag)
        if drag.from < index && index <= to { return -step }
        if to <= index && index < drag.from { return step }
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
