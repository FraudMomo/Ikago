import SwiftUI

/// A drop shadow cast by a card's outline alone, drawn behind the card with its inside cut out, so glass and
/// translucent materials stay clear.
///
/// Use it instead of `.shadow` on a card. SwiftUI casts `.shadow` from the alpha of everything inside the view,
/// so a shadowed container is rendered again into one bitmap whenever anything in it changes: every scroll frame,
/// progress tick or hover fade. This view depends only on the shape, so it renders once.
struct CardShadow<S: InsettableShape>: View {
    let shape: S
    let color: Color
    let radius: CGFloat
    var x: CGFloat = 0
    var y: CGFloat = 0
    private static var castInset: CGFloat { 0.5 }

    var body: some View {
        // The shadow is cast by a shape a half point inside the card's outline and cut by the outline itself, so the cut
        // always covers the caster's antialiased edge: no thin black line round a light card. Cutting a point past the
        // outline instead left a ring of the page, unshadowed, round a see-through card: a white outline on dark glass.
        shape.inset(by: Self.castInset).fill(.black)
            .shadow(color: color, radius: radius, x: x, y: y)
            .overlay { shape.fill(.black).blendMode(.destinationOut) }
            .compositingGroup()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
