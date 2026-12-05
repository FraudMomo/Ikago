import SwiftUI

extension UpdatePrompt.Phase {
    /// The sidebar's footer card shows an update that is ready to install, downloading or installing. The top-right card
    /// answers a check (checking, up to date, failed) and explains a download this copy can't install by itself.
    var livesInFooter: Bool {
        switch self {
        case .found(let summary, _): summary.downloadPage == nil
        case .downloading, .installing: true
        case .checking, .upToDate, .failed: false
        }
    }
}

/// An update in the sidebar's footer, one line of what it is and one button:
/// - available: "New update · Version 0.10.1" and Update, which downloads it in the background;
/// - downloading or unpacking: a progress bar in place of the second line;
/// - ready: "Update ready · Version 0.10.1" and Restart, so nothing open is lost unless the person chooses (it also
///   installs on quit, which Restart's help and the notes say).
/// Every line is short enough for the sidebar at its narrower widths, next to the button.
/// A click on the card opens the release notes over the window (`UpdateNotesSheet`). Close is Later (or Cancel while it
/// downloads): the card goes until the next check, or Ikago ▸ Check for Updates… brings it back.
struct SidebarUpdatePill: View {
    let chrome: ChromeModel
    let colors: Palette
    private var prompt: UpdatePrompt { AppUpdates.shared.prompt }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    /// An update is ready to show in this window's footer.
    static func isShown(in chrome: ChromeModel, appearsActive: Bool) -> Bool {
        let prompt = AppUpdates.shared.prompt
        return prompt.presents(in: chrome, appearsActive: appearsActive) && prompt.phase?.livesInFooter == true
    }

    var body: some View {
        if let phase = prompt.phase {
            let summary = UpdatePrompt.summary(of: phase)
            HStack(spacing: 8) {
                Button { withAnimation(.ikago) { chrome.showsUpdateNotes = true } } label: {
                    let lines = VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(title(phase)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(colors.text)
                                .fadeTruncated()
                            Spacer(minLength: 0)
                            if case .downloading(_, let fraction?) = phase {
                                Text("\(Int((fraction * 100).rounded()))%").font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(colors.secondary).fixedSize()
                            }
                        }
                        second(phase, summary)
                    }
                    // A narrow sidebar drops the icon before it cuts the words.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 9) {
                            Image(systemName: symbol(phase, summary))
                                .font(.system(size: 16)).foregroundStyle(colors.text.opacity(0.8)).frame(width: 22)
                                .contentTransition(.symbolEffect(.replace))
                            lines
                            Spacer(minLength: 0)
                        }
                        HStack(spacing: 0) { lines; Spacer(minLength: 0) }
                    }
                    .padding(.leading, 10).padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressDip())
                .help("What’s new in this update")
                .layoutPriority(1)
                if case .found(_, let ready) = phase {
                    Button(ready ? "Restart" : "Update") { withAnimation(.ikago) { prompt.install() } }
                        .buttonStyle(InkButtonStyle(colors: colors, prominent: true, compact: true))
                        .fixedSize()
                        .help(ready ? "Restart Ikago now to install the update, or it installs when you quit; your tabs come back"
                                    : "Download the update in the background")
                }
            }
            .padding(.trailing, 10).frame(minHeight: 50)
            // The whole card answers the pointer, so it reads as something to click.
            .footerCard(colors, hovered: hovering)
            .footerClose(hovering && closeLabel(phase) != nil, label: closeLabel(phase) ?? "") { later() }
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .ikagoQuick, value: hovering)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title(phase))
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }

    private func later() {
        withAnimation(reduceMotion ? nil : .island) { prompt.later() }
    }

    private func closeLabel(_ phase: UpdatePrompt.Phase) -> String? {
        switch phase {
        case .found: "Later"
        case .downloading: "Cancel Download"
        default: nil
        }
    }

    private func symbol(_ phase: UpdatePrompt.Phase, _ summary: UpdateSummary?) -> String {
        switch phase {
        case .found(_, true), .installing: "arrow.trianglehead.2.clockwise"
        case .downloading: "arrow.down.circle"
        default: summary?.security == true ? "checkmark.shield" : "sparkles"
        }
    }

    private func title(_ phase: UpdatePrompt.Phase) -> String {
        switch phase {
        case .found(_, true): "Update ready"
        case .found: "New update"  // the shield icon marks a security update
        case .downloading: "Downloading"
        default: "Installing"
        }
    }

    /// The second line: what kind of update, what happens next, or its progress.
    @ViewBuilder private func second(_ phase: UpdatePrompt.Phase, _ summary: UpdateSummary?) -> some View {
        switch phase {
        case .downloading(_, let fraction):
            UpdateProgressLine(fraction: fraction, colors: colors, height: 4).padding(.vertical, 4)
        case .installing:
            UpdateProgressLine(fraction: nil, colors: colors, height: 4).padding(.vertical, 4)
        case .found:
            Text(summary.map { "Version \($0.version)" } ?? "Ikago")
                .font(.system(size: 11)).foregroundStyle(colors.secondary).fadeTruncated()
        default:
            EmptyView()
        }
    }
}

/// After an update: "Updated · Version 0.9.1" and What's New, which opens the notes over the window (`WhatsNewSheet`).
/// Closing it, or opening the notes, puts it away for good; Ikago ▸ What's New in Ikago keeps the notes.
struct UpdatedPill: View {
    let chrome: ChromeModel
    let colors: Palette
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let notes = WhatsNew.shared.notes {
            HStack(spacing: 9) {
                // A narrow sidebar drops the icon, then the word "Version", before it cuts anything.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 9) {
                        Image(systemName: "checkmark.circle").font(.system(size: 17)).foregroundStyle(colors.text.opacity(0.8)).frame(width: 22)
                        lines("Version \(notes.version)")
                    }
                    lines("Version \(notes.version)")
                    lines(notes.version)
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                Button("What’s New") {
                    WhatsNew.shared.dismiss()
                    withAnimation(.ikago) { chrome.showWhatsNew = true }
                }
                .buttonStyle(InkButtonStyle(colors: colors, compact: true))
                .fixedSize()
            }
            .padding(.horizontal, 10).frame(height: 46)
            .footerCard(colors)
            .footerClose(hovering, label: "Close") { withAnimation(reduceMotion ? nil : .island) { WhatsNew.shared.dismiss() } }
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .ikagoQuick, value: hovering)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Ikago updated to version \(notes.version)")
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }
}

extension UpdatedPill {
    private func lines(_ version: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Updated").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(colors.text).fadeTruncated()
            Text(version).font(.system(size: 11)).foregroundStyle(colors.secondary).fadeTruncated()
        }
    }
}

/// A card that opens something: it dips a little while pressed.
private struct PressDip: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.ikagoQuick, value: configuration.isPressed)
    }
}
