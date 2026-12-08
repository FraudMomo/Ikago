import SwiftUI

/// The hairline along the top of the page card in Top Tabs (`Palette.ring`), drawn by the tab row so the active tab can open
/// it: it runs along the row's foot, the active tab's fill covers it, and the tab's own outline (`AttachedTabOutline`)
/// carries it up the arch, so tab and card read as one shape with no line across the tab's base. The card has no other
/// line: it runs to the window's edges, whose own corner rounds it.
enum PageCardEdge {
    static let width: CGFloat = 0.5
}

/// The card's top edge as seen from the tab row: a hairline along the row's bottom, across its whole width.
/// It starts and ends after the card's rounded top corners (`leadingCorner`, `trailingCorner`), where
/// `PageCardCornerEdge` takes over.
struct PageCardTopEdge: View {
    let color: Color
    var leadingCorner: CGFloat = 0
    var trailingCorner: CGFloat = 0

    var body: some View {
        Rectangle().fill(color)
            .frame(height: PageCardEdge.width)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.leading, leadingCorner)
            .padding(.trailing, trailingCorner)
            .allowsHitTesting(false)
    }
}

/// The card's hairline around a rounded top corner: the card's own shape, stroked and kept to the corner
/// (`extent`, where a continuous corner's curve ends), lying where the tab row's hairline does so the two meet in one line.
struct PageCardCornerEdge: View {
    let radius: CGFloat
    let color: Color
    var trailing = false

    /// How far a continuous corner's curve ends along each side.
    static func extent(_ radius: CGFloat) -> CGFloat { (radius * 1.6).rounded(.up) }

    var body: some View {
        let extent = Self.extent(radius)
        UnevenRoundedRectangle(topLeadingRadius: trailing ? 0 : radius,
                               topTrailingRadius: trailing ? radius : 0, style: .continuous)
            .strokeBorder(color, lineWidth: PageCardEdge.width)
            .frame(width: extent * 3, height: extent * 3)
            .frame(width: extent, height: extent, alignment: trailing ? .topTrailing : .topLeading)
            .clipped()
            // Its top lies just above the card's edge, where the row's line runs along the row's foot.
            .offset(y: -PageCardEdge.width)
            .allowsHitTesting(false)
    }
}
