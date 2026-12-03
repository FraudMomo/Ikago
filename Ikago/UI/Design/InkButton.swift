import SwiftUI

extension Palette {
    /// Ink for a primary action's fill, and what reads on it: black on white in light, white on black in dark. Neutral, so
    /// the Space's color stays in the chrome and never in a button.
    var ink: Color { isDark ? .white : .black }
    var inkInverse: Color { isDark ? .black : .white }
    /// The one warm color: something waits for the person.
    var attention: Color { Color(nsColor: .systemOrange) }
}

/// Buttons on cards and overlays (the update card and pill, the agent bar): a capsule that is ink-filled when it is the
/// primary action and a quiet tint otherwise. Settings keeps its own Space-tinted `SettingsButtonStyle`.
struct InkButtonStyle: ButtonStyle {
    let colors: Palette
    var prominent = false
    /// Footer cards: a shorter button.
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        InkButton(configuration: configuration, colors: colors, prominent: prominent, compact: compact)
    }
}

private struct InkButton: View {
    let configuration: ButtonStyleConfiguration
    let colors: Palette
    let prominent: Bool
    let compact: Bool
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: compact ? 11.5 : 12, weight: .semibold)).lineLimit(1)
            .foregroundStyle(prominent ? colors.inkInverse : colors.text)
            .padding(.horizontal, compact ? 11 : 14).frame(minWidth: compact ? 0 : 64, minHeight: compact ? 24 : 28)
            .background {
                if prominent {
                    Capsule().fill(colors.ink.opacity(pressed ? 0.66 : hovering ? 0.78 : 1))
                } else {
                    Capsule().fill(colors.text.opacity(pressed ? 0.2 : hovering ? 0.14 : 0.07))
                }
            }
            .contentShape(Capsule())
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
            .opacity(enabled ? 1 : 0.4)
            .onHover { hovering = $0 && enabled }
            .animation(.ikagoQuick, value: hovering)
            .animation(.ikagoQuick, value: pressed)
    }
}
