import SwiftUI

/// A control of a row (the sidebar's bottom row) being dragged to a new place in it.
struct ChromeItemDrag: Equatable {
    let item: ChromeItem
    /// Where the control started on screen, so it stays under the pointer while the centered row changes width (the
    /// Space dots fold).
    let origin: CGFloat
    var translation: CGFloat = 0
    /// Where the control's start is now, in the row that starts at `rowStart` on screen.
    func position(rowStart: CGFloat) -> CGFloat { origin + translation - rowStart }
}

/// How wide a row's controls are, so controls of any width can trade places. Only widths are measured: a position
/// measured in the row would include the control's own slide, and feed back into it.
typealias ChromeItemWidths = [ChromeItem: CGFloat]

extension View {
    /// Lets `item` be dragged along its row to a new place among `items`, saved to `zone` of the layout. The dragged
    /// control follows the pointer and the others slide aside by its width; the order changes once, when it is let go.
    /// `rowStart` is where the row starts on screen. A click without a drag still works as the control's own. A `fixed` control (the Space dots, whose drag reorders
    /// the Spaces) isn't dragged itself but still slides aside for the others.
    func chromeItemReorder(_ item: ChromeItem, items: [ChromeItem], zone: ChromeZone, spacing: CGFloat, rowStart: CGFloat, fixed: Bool = false,
                           widths: Binding<ChromeItemWidths>, drag: Binding<ChromeItemDrag?>, state: BrowserState) -> some View {
        modifier(ChromeItemReorder(item: item, items: items, zone: zone, spacing: spacing, rowStart: rowStart, fixed: fixed, widths: widths, drag: drag, state: state))
    }
}

struct ChromeItemReorder: ViewModifier {
    let item: ChromeItem
    let items: [ChromeItem]
    let zone: ChromeZone
    let spacing: CGFloat
    let rowStart: CGFloat
    let fixed: Bool
    @Binding var widths: ChromeItemWidths
    @Binding var drag: ChromeItemDrag?
    let state: BrowserState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Where each control sits in the row as laid out, from the start of the first.
    private var frames: [ChromeItem: CGRect] {
        var x: CGFloat = 0, result: [ChromeItem: CGRect] = [:]
        for each in items {
            let width = widths[each] ?? 0
            result[each] = CGRect(x: x, y: 0, width: width, height: 1)
            x += width + spacing
        }
        return result
    }

    /// The row's order if the dragged control were let go now: it lands where its middle is.
    private func order(for drag: ChromeItemDrag) -> [ChromeItem] {
        guard let frame = frames[drag.item] else { return items }
        let middle = drag.position(rowStart: rowStart) + frame.width / 2
        var others = items.filter { $0 != drag.item }
        let index = others.filter { (frames[$0]?.midX ?? 0) < middle }.count
        others.insert(drag.item, at: index)
        return others
    }

    private var shift: CGFloat {
        guard let drag, let frame = frames[drag.item], let mine = items.firstIndex(of: item),
              let from = items.firstIndex(of: drag.item) else { return 0 }
        if drag.item == item {
            let first = frames[items.first ?? item]?.minX ?? frame.minX, last = frames[items.last ?? item]?.maxX ?? frame.maxX
            return min(max(drag.position(rowStart: rowStart), first), last - frame.width) - frame.minX
        }
        guard let now = order(for: drag).firstIndex(of: item), let dragged = order(for: drag).firstIndex(of: drag.item) else { return 0 }
        let room = frame.width + spacing
        if mine > from && now < dragged { return -room }
        if mine < from && now > dragged { return room }
        return 0
    }

    /// Only controls the layout holds move (not the Tab Groups button the row adds for hidden groups), and only when
    /// there is another to trade places with.
    private var movable: Bool { !fixed && items.count > 1 && state.chromeLayout[zone].contains(item) }

    func body(content: Content) -> some View {
        let dragged = drag?.item == item
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widths[item] = $0 }
            .scaleEffect(dragged ? 1.08 : 1)
            .offset(x: shift)
            .zIndex(dragged ? 1 : 0)
            // The others slide aside; the dragged one follows the pointer, gliding only when the row's layout moves it.
            .animation(reduceMotion ? nil : .ikagoQuick, value: dragged ? frames[item]?.minX ?? 0 : shift)
            .highPriorityGesture(gesture, including: movable ? .all : .subviews)
            .accessibilityAction(named: "Move Left") { if movable { move(by: -1) } }
            .accessibilityAction(named: "Move Right") { if movable { move(by: 1) } }
    }

    private var gesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                if drag?.item != item {
                    guard let frame = frames[item] else { return }
                    drag = ChromeItemDrag(item: item, origin: rowStart + frame.minX)
                }
                drag?.translation = value.translation.width
            }
            .onEnded { _ in
                guard let current = drag, current.item == item else { return }
                let order = order(for: current)
                withAnimation(reduceMotion ? nil : .ikagoQuick) {
                    place(order)
                    drag = nil
                }
            }
    }

    /// Saves the dragged control before the control that now follows it (the end when none does).
    private func place(_ order: [ChromeItem]) {
        guard let index = order.firstIndex(of: item) else { return }
        let next = order.dropFirst(index + 1).first { state.chromeLayout[zone].contains($0) }
        state.chromeLayout.place(item, in: zone, before: next)
    }

    private func move(by offset: Int) {
        guard let index = items.firstIndex(of: item) else { return }
        var order = items
        order.remove(at: index)
        order.insert(item, at: min(max(index + offset, 0), order.count))
        withAnimation(reduceMotion ? nil : .ikagoQuick) { place(order) }
    }
}
