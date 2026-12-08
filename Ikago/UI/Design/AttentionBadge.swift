import SwiftUI

/// A tab's news, as macOS draws a Dock badge: a red capsule with the count, or a dot when no count is known.
/// `tab.attention` is the model; `TabAttention.visible(whileActive:)` says what to draw for the tab on screen.
struct AttentionBadge: View {
    let attention: TabAttention

    var body: some View {
        Group {
            if let text = attention.countText {
                Text(text)
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4.5)
                    .frame(minWidth: 15, minHeight: 15)
                    .background(Capsule().fill(Self.red))
            } else {
                Circle().fill(Self.red).frame(width: 9, height: 9)
            }
        }
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel(attention.spokenLabel ?? "")
    }

    private static let red = Color(nsColor: .systemRed)
}

extension View {
    /// The badge at an icon's top-trailing corner, over its edge so the icon stays whole. Nothing for a tab without news.
    /// `surface` names where it is drawn ("grid", "rail", "top"), for the layout checks.
    func attentionCorner(_ tab: TabItem, active: Bool, surface: String) -> some View {
        modifier(AttentionCorner(tab: tab, active: active, surface: surface))
    }
}

private struct AttentionCorner: ViewModifier {
    let tab: TabItem
    let active: Bool
    let surface: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shown = tab.attention.visible(whileActive: active)
        content
            .overlay(alignment: .topTrailing) {
                if shown != .none {
                    AttentionBadge(attention: shown)
                        .recordLayout("attention-\(surface)-\(tab.id)")
                        .offset(x: shown.countText == nil ? 4 : 6, y: shown.countText == nil ? -4 : -5)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .ikagoQuick, value: shown)
    }
}
