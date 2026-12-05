import AppKit
import SwiftUI

/// The mark of the agent that's connected (Claude, OpenAI, Gemini…), from `Resources/agent-logos` (Simple Icons, see
/// THIRD_PARTY_NOTICES.md), tinted in the brand's color; sparkles for an agent Ikago doesn't know. Used only to show which
/// agent is driving.
struct AgentLogo: View {
    let brand: AgentIdentity.Brand
    var size: CGFloat = 16

    @MainActor private static var images: [AgentIdentity.Brand: NSImage] = [:]

    @MainActor static func image(_ brand: AgentIdentity.Brand) -> NSImage? {
        if let image = images[brand] { return image }
        guard brand != .generic,
              let url = Bundle.main.url(forResource: brand.rawValue, withExtension: "svg", subdirectory: "agent-logos"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        images[brand] = image
        return image
    }

    var body: some View {
        Group {
            if let image = Self.image(brand) {
                Image(nsImage: image).renderingMode(.template).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .foregroundStyle(brand.tint)
            } else {
                Image(systemName: "sparkles").resizable().aspectRatio(contentMode: .fit).fontWeight(.semibold)
                    .foregroundStyle(brand.tint)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension AgentIdentity.Brand {
    /// The brand's own color; the black marks follow the text color so they read in dark mode.
    var tint: AnyShapeStyle {
        switch self {
        case .claude: AnyShapeStyle(Color(hex: 0xD97757))
        case .gemini: AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x4285F4), Color(hex: 0x9B72CB), Color(hex: 0xD96570)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        case .zed: AnyShapeStyle(Color(hex: 0x084CCF))
        case .generic: AnyShapeStyle(Color(hex: 0x7C3AED))
        case .openai, .cursor, .copilot, .windsurf: AnyShapeStyle(.primary)
        }
    }

    /// The pulse around a working badge.
    var accent: Color {
        switch self {
        case .claude: Color(hex: 0xD97757)
        case .gemini: Color(hex: 0x9B72CB)
        case .zed: Color(hex: 0x084CCF)
        case .generic: Color(hex: 0x7C3AED)
        case .openai: Color(hex: 0x10A37F)
        case .cursor, .copilot, .windsurf: Color.secondary
        }
    }
}

/// An agent's mark on a small disc: on a tab's icon while that agent drives it, in its bar, and in Settings. While it
/// works a soft ring pulses out of the disc.
struct AgentBadge: View {
    let agent: AgentIdentity
    var working = false
    /// Held by the person: a small pause mark on the disc, no pulse.
    var paused = false
    /// The disc's diameter.
    var size: CGFloat = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.drawsPicture) private var drawsPicture

    var body: some View {
        AgentLogo(brand: agent.brand, size: size * (size < 16 ? 0.72 : 0.6))
            .frame(width: size, height: size)
            .background(Circle().fill(Color(nsColor: .textBackgroundColor)))
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.18), radius: 1, y: 0.5)
            .overlay(alignment: .bottomTrailing) {
                if paused {
                    Image(systemName: "pause.fill").font(.system(size: max(5, size * 0.28), weight: .bold)).foregroundStyle(.white)
                        .frame(width: size * 0.48, height: size * 0.48).background(Circle().fill(Color.gray))
                        .offset(x: size * 0.12, y: size * 0.12)
                }
            }
            .background {
                if working {
                    if reduceMotion || drawsPicture {
                        // No pulse (or a picture, which can't hold an AppKit view): a still ring says it works.
                        Circle().stroke(agent.brand.accent, lineWidth: 1.2).scaleEffect(1.25).opacity(0.6)
                    } else {
                        AgentPulse(color: NSColor(agent.brand.accent), lineWidth: 1.2)
                    }
                }
            }
            .help("\(agent.name) is driving this tab")
            .accessibilityElement()
            .accessibilityLabel("\(agent.name) is driving this tab")
    }
}

/// The soft ring that pulses out of a working agent's badge: a Core Animation animation on a layer, so the render server
/// runs it and Ikago does nothing per frame. (A SwiftUI `repeatForever` here re-evaluated the window's views on every
/// frame, about a fifth of a core, for as long as an agent had a call open.) It fills the badge's frame and takes no hits.
struct AgentPulse: NSViewRepresentable {
    let color: NSColor
    var lineWidth: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> AgentPulseView { AgentPulseView() }
    func updateNSView(_ view: AgentPulseView, context: Context) {
        view.ring.strokeColor = color.cgColor
        view.ring.lineWidth = lineWidth
        view.animates = !reduceMotion
    }
}

final class AgentPulseView: RenderServerView {
    let ring = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        ring.fillColor = nil
        ring.opacity = 0
        layer?.addSublayer(ring)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isAnimating: Bool { ring.animation(forKey: "pulse") != nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.frame = bounds
        ring.path = CGPath(ellipseIn: bounds.insetBy(dx: ring.lineWidth / 2, dy: ring.lineWidth / 2), transform: nil)
        CATransaction.commit()
        refresh()
    }

    override func refresh() {
        ring.removeAnimation(forKey: "pulse")
        guard shouldRun else { return }
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 1
        grow.toValue = 1.55
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.7
        fade.toValue = 0
        let pulse = CAAnimationGroup()
        pulse.animations = [grow, fade]
        pulse.duration = 1.3
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pulse.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        ring.add(pulse, forKey: "pulse")
    }
}
