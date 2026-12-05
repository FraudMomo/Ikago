import SwiftUI

/// A row that hugs its content when it fits and scrolls sideways when it doesn't, never cut hard: the edge with more
/// beyond it fades out. `focus` (a view's `id` inside the row) is kept in view, centred, with its neighbours either side.
struct OverflowScroll<Content: View>: View {
    var fade: CGFloat = 18
    var focus: AnyHashable?
    @ViewBuilder let content: Content
    @State private var more = More()

    /// Whether there is more of the row before and after what shows.
    private struct More: Equatable {
        var leading = false
        var trailing = false
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            content
            ScrollViewReader { proxy in
                ScrollView(.horizontal) { content }
                    .scrollIndicators(.never)
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .onScrollGeometryChange(for: More.self) { geometry in
                        let offset = geometry.contentOffset.x + geometry.contentInsets.leading
                        return More(leading: offset > 0.5,
                                    trailing: offset + geometry.containerSize.width < geometry.contentSize.width - 0.5)
                    } action: { more = $1 }
                    .mask {
                        HStack(spacing: 0) {
                            LinearGradient(colors: [more.leading ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing)
                                .frame(width: fade)
                            Color.black
                            LinearGradient(colors: [.black, more.trailing ? .clear : .black], startPoint: .leading, endPoint: .trailing)
                                .frame(width: fade)
                        }
                    }
                    .animation(.ikagoQuick, value: more)
                    .onAppear { if let focus { proxy.scrollTo(focus, anchor: .center) } }
                    .onChange(of: focus) { _, focus in
                        if let focus { withAnimation(.ikago) { proxy.scrollTo(focus, anchor: .center) } }
                    }
            }
        }
    }
}
