import SwiftUI

/// The Space the window just switched to, shown briefly over the page (`SpaceCapsuleView`). One per window; the shell
/// feeds it from the active Space changing, so every way of switching shows it.
@MainActor
@Observable
final class SpaceCapsule {
    static let hold = Duration.seconds(1)

    /// The Space on show; nil once the capsule has gone.
    private(set) var space: SpaceProfile?
    /// Its colors: a swipe shows the capsule as the fingers let go, before the window has taken them.
    private(set) var colors: Palette?
    @ObservationIgnored private var hiding: Task<Void, Never>?

    /// Shows `space` in `colors`, replacing a capsule still up, and starts the hold again.
    func show(_ space: SpaceProfile, colors: Palette) {
        self.space = space
        self.colors = colors
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: Self.hold)
            guard !Task.isCancelled else { return }
            self?.space = nil
        }
    }
}

/// A capsule at the top of the page with the Space's icon and name in its colors, on glass. It takes no pointer and no
/// focus; VoiceOver hears the name as an announcement instead. A second switch changes the text in place.
struct SpaceCapsuleView: View {
    let capsule: SpaceCapsule
    let colors: Palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = capsule.colors ?? colors
        ZStack {
            if let space = capsule.space {
                ZStack {
                    HStack(spacing: 7) {
                        SpaceIcon(icon: space.symbol, size: 13, weight: .medium)
                        Text(space.name).font(.system(size: 13, weight: .medium)).fadeTruncated()
                    }
                    .foregroundStyle(colors.text)
                    .id(space.id)
                    .transition(.opacity)
                }
                .frame(maxWidth: 280)
                .fixedSize(horizontal: true, vertical: false)  // as wide as the name, up to 280
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                // The Space's color over the glass: the page behind is anything, white included, and the ink is chosen for this color.
                .background(Capsule().fill(colors.tint.opacity(0.78)))
                .surface(Capsule(), colors)
                .recordLayout("space-capsule")
                .padding(4)  // room for the surface's shadow
                .padding(.top, 10)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            }
        }
        // In at once, out more gently: it answers the switch the moment it happens.
        .animation(reduceMotion ? .easeInOut(duration: 0.12) : capsule.space == nil ? .ikago : .ikagoQuick, value: capsule.space?.id)
        .onChange(of: capsule.space?.id) { _, id in
            if id != nil, let name = capsule.space?.name { AccessibilityNotification.Announcement(name).post() }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
