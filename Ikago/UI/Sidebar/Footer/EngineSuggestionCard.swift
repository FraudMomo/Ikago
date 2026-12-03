import SwiftUI

/// "Play tiktok.com in WebKit?": a page on Chromium found media it can't play (`EngineSuggestions`). A card in the
/// sidebar's footer, or (with the sidebar hidden, as icons, or in Top Tabs) one at the window's top right, like the
/// agents'. It arrives with a short shake, an alert asking for an answer. Open Once moves this tab now; Always makes it
/// a rule for the site (not in a private window, which has no rules). The × always shows: it puts the question away for
/// the site, for good (in a private window, for that window). Nothing happens unless the person asks.
struct EngineSuggestionCard: View {
    let state: BrowserState
    let suggestion: EngineSuggestion
    let colors: Palette
    weak var commands: BrowserCommands?
    /// The card at the window's top right instead of the sidebar's footer.
    var floating = false
    /// Counts the shakes: one each time a suggestion arrives.
    @State private var shakes = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var controller: BrowserWindowController? { commands as? BrowserWindowController }
    private var motion: Animation? { reduceMotion ? nil : .island }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 9) {
                // The update card's icon: an outline glyph in the ink, so the footer cards read as one family.
                Image(systemName: "exclamationmark.triangle").font(.system(size: 16)).foregroundStyle(colors.text.opacity(0.8))
                    .frame(width: 22, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(colors.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(suggestion.detail).font(.system(size: 11)).foregroundStyle(colors.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                FooterCloseButton(label: state.isPrivate ? "Don’t Ask in This Window" : "Don’t Ask for \(suggestion.site)") {
                    withAnimation(motion) { state.turnOffEngineSuggestion() }
                }
            }
            // Buttons at their own size under the text, as on the update card: two full-width slabs outweighed the question.
            HStack(spacing: 6) {
                Button("Open Once") { withAnimation(motion) { controller?.openSuggestionInWebKit() } }
                    .buttonStyle(InkButtonStyle(colors: colors, prominent: true, compact: true))
                    .help("Open this tab in WebKit this time")
                if !state.isPrivate {
                    Button("Always") { withAnimation(motion) { controller?.alwaysOpenSuggestionInWebKit() } }
                        .buttonStyle(InkButtonStyle(colors: colors, compact: true))
                        .help("Always open \(suggestion.site) in WebKit")
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 31)
        }
        .padding(10)
        .frame(width: floating ? 280 : nil)
        .frame(maxWidth: floating ? nil : .infinity, alignment: .leading)
        .modifier(Surface(colors: colors, floating: floating))
        .keyframeAnimator(initialValue: CGFloat(0), trigger: shakes) { card, x in card.offset(x: x) } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(-6, duration: 0.07)
                CubicKeyframe(5, duration: 0.09)
                CubicKeyframe(-3, duration: 0.08)
                CubicKeyframe(1.5, duration: 0.07)
                CubicKeyframe(0, duration: 0.07)
            }
        }
        // Shaken once the card has come in, for each new site; Reduce Motion keeps only the fade.
        .task(id: suggestion.site) {
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .milliseconds(220))
            if !Task.isCancelled { shakes += 1 }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(suggestion.title) \(suggestion.detail)")
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }

    private struct Surface: ViewModifier {
        let colors: Palette
        let floating: Bool

        func body(content: Content) -> some View {
            if floating { content.modalSurface(colors, radius: Radius.card) } else { content.footerCard(colors) }
        }
    }
}
