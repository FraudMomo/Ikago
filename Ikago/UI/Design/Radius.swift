import CoreGraphics

/// The corner radii Ikago uses, smallest to largest. Every rounded shape in the chrome takes one of these, so corners
/// read as one family: the larger the surface, the larger its radius, and a shape nested in another with padding `p`
/// uses the outer radius minus `p` where that lands on the scale.
enum Radius {
    /// Rows inside menus and lists on a card (suggestions, chips, thumbnails).
    static let inner: CGFloat = 6
    /// Small controls: fields in sheets, buttons, tiles in mockups.
    static let control: CGFloat = 8
    /// Sidebar rows, group headers and pills, the address fields, rail tiles, hover fills.
    static let row: CGFloat = 10
    /// Everything that floats over the window: modals, sheets, prompt cards, popovers, dropdowns, footer cards, the hover
    /// card, the assistant in Top Tabs. One corner for all of them, smaller than the window's so they read as on top of
    /// it. (The page and the sidebar that slides in are concentric with the window: `window` minus their margin.)
    static let card: CGFloat = 12
    /// Page-sized panels: link previews (Peek), and the assistant's question bubbles.
    static let sheet: CGFloat = 16
    /// The window's own corner (macOS 26, continuous). There is no API for it: measured from a window shot with a
    /// contrasting color over the whole window (the driver's `windowfill`, 2x): the corner's edge, fitted with Apple's
    /// continuous curve, is 15.5 pt for Ikago's window style (full-size content view, unified toolbar), and 16 reads the
    /// same. A card inset `p` from the window's edge is concentric with it at `window - p`.
    static let window: CGFloat = 16
    /// The floating command bar, after Spotlight: a capsule at its 52 pt resting height, a soft card once it opens.
    static let bar: CGFloat = 26
}
