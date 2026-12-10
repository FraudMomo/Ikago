import SwiftUI

/// Every card, prompt, sheet and popover Ikago draws over the window shares one look (`ModalSurface`): one corner
/// (`Radius.card`), a deep shadow with a crisp contact line under it, and no outline. With Liquid Glass at Everywhere it is
/// Liquid Glass tinted with the card's color, which draws its own edge, so the page shows through blurred and text
/// still reads; below that, or with Reduce Transparency, it is opaque (white in light, a raised gray in dark) with a faint
/// light edge from above on dark cards. Text on it uses `Palette.card`, so it reads whatever the Space's color is.
extension View {
    func modalCard(_ colors: Palette, width: CGFloat) -> some View {
        padding(20).frame(width: width).modalSurface(colors)
    }

    func modalSurface(_ colors: Palette, radius: CGFloat = ModalMetrics.radius) -> some View {
        modifier(ModalSurface(colors: colors, radius: radius))
    }

    /// The edge of a card: none in light mode (the fill and the soft shadow define it), and in dark a very faint light line
    /// that fades from the top, never a dark outline. Not on glass (`onGlass`), which draws its own edge.
    @ViewBuilder
    func softEdge<S: InsettableShape>(_ shape: S, _ colors: Palette, onGlass: Bool = false) -> some View {
        if colors.isDark && !onGlass {
            overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.1), .white.opacity(0)], startPoint: .top, endPoint: .bottom),
                                       lineWidth: 0.5).allowsHitTesting(false))
        } else {
            self
        }
    }

    /// A text field on a card: a recessed native fill with a crisp hairline edge.
    func modalInput(_ colors: Palette) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        return textFieldStyle(.plain).font(.system(size: 13))
            .padding(.horizontal, 10).frame(height: 32)
            .background(shape.fill(ModalMetrics.input(colors)))
            .overlay(shape.strokeBorder(ModalMetrics.inputBorder(colors), lineWidth: 0.5).allowsHitTesting(false))
    }

    /// A group of rows on a card (a login's username and password, inspector sections): tactile macOS grouped container.
    func modalInset(_ colors: Palette, radius: CGFloat = Radius.control) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(shape.fill(ModalMetrics.inset(colors)))
            .overlay(shape.strokeBorder(ModalMetrics.insetBorder(colors), lineWidth: 0.5).allowsHitTesting(false))
    }
}

enum ModalMetrics {
    static let radius: CGFloat = Radius.card
    /// Small cards at the window's corner (save a password, a permission, an update): this wide.
    static let promptWidth: CGFloat = 340
    static let padding: CGFloat = 16
    static func card(_ colors: Palette) -> Color { colors.isDark ? Color(hex: 0x222225) : Color(hex: 0xF5F5F7) }
    static func field(_ colors: Palette) -> Color { colors.isDark ? Color.white.opacity(0.065) : Color.black.opacity(0.05) }
    /// Grouped section surface: lifted frosted white in light mode, subtle raised tray in dark mode (macOS inspector look).
    static func inset(_ colors: Palette) -> Color { colors.isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.62) }
    static func insetBorder(_ colors: Palette) -> Color { colors.isDark ? Color.white.opacity(0.085) : Color.black.opacity(0.075) }
    static func input(_ colors: Palette) -> Color { colors.isDark ? Color.black.opacity(0.28) : Color.black.opacity(0.045) }
    static func inputBorder(_ colors: Palette) -> Color { colors.isDark ? Color.white.opacity(0.1) : Color.black.opacity(0.1) }
}

extension Palette {
    /// The palette for content on a card: ink chosen for the card's own color, not the Space's.
    var card: Palette { Palette(self, over: NSColor(ModalMetrics.card(self)), panelIsSurface: true) }
}

private struct ModalSurface: ViewModifier {
    let colors: Palette
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let isGlass = colors.glassCards && !reduceTransparency
        surfaced(content, shape: shape, isGlass: isGlass)
            .overlay {
                if !isGlass {
                    shape.inset(by: 0.5)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(colors.isDark ? 0.16 : 0.85), .white.opacity(colors.isDark ? 0.02 : 0.15)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.75
                        )
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if !isGlass {
                    shape.strokeBorder(Color.black.opacity(colors.isDark ? 0.55 : 0.12), lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
            }
            .background {
                CardShadow(shape: shape, color: .black.opacity(colors.isDark ? 0.56 : 0.2), radius: 38, y: 18)
                CardShadow(shape: shape, color: .black.opacity(colors.isDark ? 0.34 : 0.09), radius: 10, y: 5)
                CardShadow(shape: shape, color: .black.opacity(colors.isDark ? 0.48 : 0.12), radius: 1.5, y: 0.5)
            }
    }

    /// Liquid Glass at Everywhere (genuine optical refraction and Apple's glass rim, tinted enough to stay crisp and
    /// weighty over busy pages); heavy native `.thickMaterial` frost below Everywhere; solid only under Reduce Transparency.
    @ViewBuilder private func surfaced(_ content: Content, shape: RoundedRectangle, isGlass: Bool) -> some View {
        if reduceTransparency {
            content.background(shape.fill(ModalMetrics.card(colors)))
        } else if isGlass {
            content.glassEffect(.regular.tint(ModalMetrics.card(colors).opacity(colors.isDark ? 0.48 : 0.58)), in: shape)
        } else {
            content.background {
                shape.fill(.thickMaterial)
                    .environment(\.colorScheme, colors.isDark ? .dark : .light)
                    .overlay(shape.fill(ModalMetrics.card(colors).opacity(colors.isDark ? 0.55 : 0.68)))
            }
        }
    }
}

/// The dim behind a modal: the page steps back so the floating sheet commands focus.
struct ModalBackdrop: View {
    let isDark: Bool
    var body: some View { Color.black.opacity(isDark ? 0.42 : 0.22) }
}

/// The top of a prompt card: an icon on a quiet tile, the title and a line under it, and Close.
struct CardHeader<Icon: View>: View {
    let title: String
    var subtitle: String? = nil
    let colors: Palette
    var close: (() -> Void)? = nil
    var closeLabel = "Close"
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            icon()
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ModalMetrics.field(colors)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(colors.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(colors.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, subtitle == nil ? 6 : 0)
            Spacer(minLength: 4)
            if let close { ModalCloseButton(colors: colors, action: close, label: closeLabel).padding(.top, -2).padding(.trailing, -4) }
        }
    }
}

extension CardHeader where Icon == CardSymbol {
    init(_ title: String, subtitle: String? = nil, symbol: String, colors: Palette, close: (() -> Void)? = nil) {
        self.init(title: title, subtitle: subtitle, colors: colors, close: close) { CardSymbol(name: symbol, colors: colors) }
    }
}

/// An SF Symbol in a card header's tile: monochrome ink, never a colored badge.
struct CardSymbol: View {
    let name: String
    let colors: Palette
    var body: some View {
        Image(systemName: name).font(.system(size: 13, weight: .medium)).foregroundStyle(colors.text.opacity(0.8))
    }
}

/// A card's buttons, as one row: an optional quiet link at the leading edge, then the actions, the primary one last.
struct CardActions<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            leading()
            Spacer(minLength: 8)
            trailing()
        }
    }
}

extension CardActions where Leading == EmptyView {
    init(@ViewBuilder trailing: @escaping () -> Trailing) { self.init(leading: { EmptyView() }, trailing: trailing) }
}

/// A quiet text button at the leading edge of a card's actions ("Never for This Site", "Skip This Version").
struct CardLinkButtonStyle: ButtonStyle {
    let colors: Palette
    func makeBody(configuration: Configuration) -> some View { CardLink(configuration: configuration, colors: colors) }

    /// Secondary text that turns to the ink under the pointer, so it reads as something to click.
    private struct CardLink: View {
        let configuration: ButtonStyleConfiguration
        let colors: Palette
        @State private var hovering = false

        var body: some View {
            configuration.label.font(.system(size: 11.5))
                .foregroundStyle((hovering ? colors.text : colors.secondary).opacity(configuration.isPressed ? 0.6 : 1))
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .animation(.ikagoQuick, value: hovering)
        }
    }
}

struct ModalHeading: View {
    let title: String
    var subtitle: String? = nil
    let colors: Palette
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(colors.text)
                if let subtitle { Text(subtitle).font(.system(size: 12)).foregroundStyle(colors.secondary) }
            }
            Spacer(minLength: 0)
            ModalCloseButton(colors: colors, action: close)
        }
    }
}

struct ModalCloseButton: View {
    let colors: Palette
    let action: () -> Void
    var label = "Close"
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(colors.secondary).frame(width: 24, height: 24)
                .background(Circle().fill(colors.hover.opacity(hovering ? 2 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(SiteCardPressStyle(scale: 0.88))
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .accessibilityLabel(label)
    }
}

/// Footer buttons on cards and sheets: the same capsules as everywhere else (`InkButtonStyle`), ink for the primary.
struct ModalButtonStyle: ButtonStyle {
    let colors: Palette
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        InkButtonStyle(colors: colors, prominent: primary).makeBody(configuration: configuration)
    }
}
