import AppKit
import SwiftUI

/// Settings ▸ Appearance ▸ Liquid Glass: a track with a detent for each `GlassLevel` and a thumb that is itself a piece of
/// Liquid Glass. Click anywhere on it or drag; the thumb follows the pointer and the level snaps as it passes a detent,
/// the thumb settling on it at the end. The arrow keys, Home and End step it while it has focus, and VoiceOver adjusts
/// it. The level's name above the track morphs into the next one's, and an icon under each detent says what it adds.
struct GlassLevelSlider: View {
    @Binding var level: GlassLevel
    @State private var dragX: CGFloat?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    static let width: CGFloat = 264
    private static let thumb = CGSize(width: 34, height: 22)
    private static let trackHeight: CGFloat = 5
    private static let inset = thumb.width / 2
    /// By `GlassLevel.step`.
    private static let symbols = ["circle.slash", "square.stack", "capsule", "sidebar.left", "macwindow"]

    /// Where `level`'s detent is, from the track's left edge.
    static func position(of level: GlassLevel) -> CGFloat {
        inset + (width - 2 * inset) * CGFloat(level.step) / CGFloat(GlassLevel.allCases.count - 1)
    }

    /// The level whose detent is nearest `x`.
    static func level(at x: CGFloat) -> GlassLevel {
        GlassLevel.allCases.min { abs(position(of: $0) - x) < abs(position(of: $1) - x) } ?? .off
    }

    private var motion: Animation? { reduceMotion ? nil : .smooth(duration: 0.2) }

    var body: some View {
        let thumbX = dragX ?? Self.position(of: level)
        VStack(alignment: .leading, spacing: 6) {
            Text(level.name)
                .font(.system(size: 13, weight: .semibold))
                .contentTransition(.interpolate)
                .frame(height: 16, alignment: .leading)
                .padding(.leading, 2)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12)).frame(height: Self.trackHeight)
                    .padding(.horizontal, Self.inset)
                Capsule().fill(Color.settingsAccent).frame(width: thumbX - Self.inset, height: Self.trackHeight)
                    .padding(.leading, Self.inset)
                ForEach(GlassLevel.allCases) { stop in
                    Circle().fill(stop <= level ? Color.white.opacity(0.9) : Color.primary.opacity(0.3))
                        .frame(width: 4, height: 4)
                        .position(x: Self.position(of: stop), y: Self.thumb.height / 2)
                }
                thumb.position(x: thumbX, y: Self.thumb.height / 2)
            }
            .frame(width: Self.width, height: Self.thumb.height)
            ZStack(alignment: .leading) {
                ForEach(GlassLevel.allCases) { stop in
                    Image(systemName: Self.symbols[stop.step])
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(stop == level ? Color.primary : Color.secondary.opacity(0.7))
                        .position(x: Self.position(of: stop), y: 8)
                }
            }
            .frame(width: Self.width, height: 16)
        }
        .frame(width: Self.width)
        .contentShape(Rectangle())
        .gesture(drag)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress { press in
            switch press.key {
            case .leftArrow, .downArrow: step(-1)
            case .rightArrow, .upArrow: step(1)
            case .home: choose(.off)
            case .end: choose(.everywhere)
            default: return .ignored
            }
            return .handled
        }
        .help("Liquid Glass: \(level.summary)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Liquid Glass")
        .accessibilityValue(level.name)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(1)
            case .decrement: step(-1)
            @unknown default: break
            }
        }
    }

    private var thumb: some View {
        Capsule().fill(.clear)
            .frame(width: Self.thumb.width, height: Self.thumb.height)
            .glassEffect(.regular.tint(.white.opacity(scheme == .dark ? 0.2 : 0)).interactive(), in: Capsule())
            .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
            .overlay { if focused { Capsule().strokeBorder(Color.settingsAccent, lineWidth: 2).padding(-2) } }
            .allowsHitTesting(false)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let x = min(max(value.location.x, Self.inset), Self.width - Self.inset)
                // The first touch glides the thumb to the pointer (a click); after that it follows it.
                withAnimation(dragX == nil ? motion : nil) { dragX = x }
                let target = Self.level(at: x)
                if target != level {
                    choose(target)
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                }
            }
            .onEnded { _ in withAnimation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.2)) { dragX = nil } }
    }

    private func step(_ offset: Int) {
        if let next = GlassLevel(step: level.step + offset) { choose(next) }
    }

    private func choose(_ next: GlassLevel) {
        withAnimation(motion) { level = next }
    }
}
