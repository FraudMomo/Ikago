import SwiftUI

/// Hide Agents Group (`BrowserState.hideAgentsFolder`, as its context menu): a small round button that shows at the end
/// of the group's header or chip while the pointer is over it, so it takes no trip to the menu. It replaces what sits
/// there (the shut group's icons and count) while it shows, so nothing moves.
struct AgentsHideButton: View {
    let state: BrowserState
    let colors: Palette
    var size: CGFloat = Self.sidebarSize
    /// The sidebar's button; the chip's is smaller.
    static let sidebarSize: CGFloat = 20
    /// What an open chip adds at its end, so the chip's 16 pt button sits clear of its name.
    static let chipRoom: CGFloat = 8
    @State private var hovering = false

    var body: some View {
        // On the group's own black or white, in its ink: quiet at rest, full under the pointer, with a soft disc as every chrome
        // button gets.
        let ink = AgentsLook.ink(colors)
        Button { withAnimation(.ikago) { state.hideAgentsFolder() } } label: {
            Image(systemName: MenuSymbol.hide)
                .font(.system(size: max(9, size * 0.52), weight: .medium))
                .foregroundStyle(ink.opacity(hovering ? 1 : 0.6))
                .frame(width: size, height: size)
                .background(Circle().fill(ink.opacity(hovering ? 0.14 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .help("Hide Agents Group")
        .accessibilityLabel("Hide Agents Group")
    }

    /// Whether the header or chip is hovered: the pointer, or in a DEBUG driver run the step that pretends one.
    static func shows(hovering: Bool) -> Bool {
        #if DEBUG
        return hovering || AgentsHideProbe.forced
        #else
        return hovering
        #endif
    }

    private struct PressStyle: ButtonStyle {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1)
                .animation(.ikagoQuick, value: configuration.isPressed)
        }
    }
}
