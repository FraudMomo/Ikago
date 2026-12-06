import SwiftUI

/// A row that hugs its content when it fits and scrolls sideways when it doesn't, never cut hard: the edge with more
/// beyond it fades out. `focus` (a view's `id` inside it) is kept in view, centred, with its neighbours either side.
/// With `axis: .vertical`, a column that always scrolls (still only when there is more than shows): its frame caps it at
/// its content's height. Swapping in a scroller as it grew short would put new views in place of its items while it
/// collapses or opens.
struct OverflowScroll<Content: View>: View {
    var axis: Axis = .horizontal
    var fade: CGFloat = 18
    var focus: AnyHashable?
    @ViewBuilder let content: Content
    @State private var more = More()

    /// Whether there is more before and after what shows.
    private struct More: Equatable {
        var leading = false
        var trailing = false
    }

    private var axes: Axis.Set { axis == .horizontal ? .horizontal : .vertical }

    var body: some View {
        if axis == .vertical {
            scroller
        } else {
            ViewThatFits(in: axes) {
                content
                scroller
            }
        }
    }

    private var scroller: some View {
        ScrollViewReader { proxy in
            ScrollView(axes) { content }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize, axes: axes)
                .onScrollGeometryChange(for: More.self) { geometry in
                    let horizontal = axis == .horizontal
                    let offset = horizontal ? geometry.contentOffset.x + geometry.contentInsets.leading
                                            : geometry.contentOffset.y + geometry.contentInsets.top
                    let shown = horizontal ? geometry.containerSize.width : geometry.containerSize.height
                    let whole = horizontal ? geometry.contentSize.width : geometry.contentSize.height
                    return More(leading: offset > 0.5, trailing: offset + shown < whole - 0.5)
                } action: { more = $1 }
                .mask { mask }
                .animation(.ikagoQuick, value: more)
                .onAppear { if let focus { proxy.scrollTo(focus, anchor: .center) } }
                .onChange(of: focus) { _, focus in
                    if let focus { withAnimation(.ikago) { proxy.scrollTo(focus, anchor: .center) } }
                }
        }
    }

    /// Solid where the content shows, fading out at an edge with more beyond it.
    @ViewBuilder private var mask: some View {
        let (start, end): (UnitPoint, UnitPoint) = axis == .horizontal ? (.leading, .trailing) : (.top, .bottom)
        let first = LinearGradient(colors: [more.leading ? .clear : .black, .black], startPoint: start, endPoint: end)
        let last = LinearGradient(colors: [.black, more.trailing ? .clear : .black], startPoint: start, endPoint: end)
        if axis == .horizontal {
            HStack(spacing: 0) { first.frame(width: fade); Color.black; last.frame(width: fade) }
        } else {
            VStack(spacing: 0) { first.frame(height: fade); Color.black; last.frame(height: fade) }
        }
    }
}
