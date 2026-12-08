import CoreGraphics

/// Where a sticky note sits over the page area, from the placement it is saved with (`StickyPlacement`): the fractions
/// say how far along the room the page leaves the note, so it stays in view and in place as the window changes size.
enum StickyLayout {
    static let note = CGSize(width: 224, height: 188)
    static let tab = CGSize(width: 26, height: 76)
    /// A page area narrower or shorter than this takes the note down to what fits.
    static let margin: CGFloat = 8

    static func size(collapsed: Bool, in area: CGSize) -> CGSize {
        let wanted = collapsed ? tab : note
        return CGSize(width: min(wanted.width, max(0, area.width - margin * 2)), height: min(wanted.height, max(0, area.height - margin * 2)))
    }

    /// The top left corner. A collapsed note is a tab at the edge nearer its place, at the height it had.
    static func origin(of placement: StickyPlacement, in area: CGSize) -> CGPoint {
        let size = size(collapsed: placement.collapsed, in: area)
        let room = CGSize(width: max(0, area.width - size.width), height: max(0, area.height - size.height))
        let x = placement.collapsed ? (placement.x < 0.5 ? 0 : room.width) : placement.x * room.width
        return CGPoint(x: x, y: placement.y * room.height)
    }

    /// The placement for a note whose top left corner was dragged to `origin`; a collapsed one only moves along its edge.
    static func placement(dragging placement: StickyPlacement, to origin: CGPoint, in area: CGSize) -> StickyPlacement {
        let size = size(collapsed: placement.collapsed, in: area)
        let room = CGSize(width: area.width - size.width, height: area.height - size.height)
        var moved = placement
        if !placement.collapsed, room.width > 0 { moved.x = StickyPlacement.fraction(origin.x / room.width) }
        if room.height > 0 { moved.y = StickyPlacement.fraction(origin.y / room.height) }
        return moved
    }
}
