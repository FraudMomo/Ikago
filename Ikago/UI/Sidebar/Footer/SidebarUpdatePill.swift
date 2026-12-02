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

/// An update in the sidebar's footer: "Update available" (Update downloads it and restarts) or "Update ready" (Restart
/// finishes it), its version, and one ink button. A click on the card opens it in place into the notes, with Skip This
/// Version and Later. Close is Later: the card goes until the next check, or Ikago ▸ Check for Updates… brings it back.
/// Downloading and installing show a thin progress line along its foot.
struct SidebarUpdatePill: View {
    let chrome: ChromeModel
    let colors: Palette
    private var prompt: UpdatePrompt { AppUpdates.shared.prompt }
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    /// An update is ready to show in the footer.
    static func isShown(appearsActive: Bool) -> Bool {
        let prompt = AppUpdates.shared.prompt
        return prompt.presents(appearsActive: appearsActive) && prompt.phase?.livesInFooter == true
    }

    private var expanded: Bool { chrome.showsUpdateDetails }
    private var motion: Animation? { reduceMotion ? nil : .island }

    var body: some View {
        if Self.isShown(appearsActive: appearsActive), let phase = prompt.phase {
            let summary = UpdatePrompt.summary(of: phase)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Button { withAnimation(motion) { chrome.showsUpdateDetails.toggle() } } label: {
                        HStack(spacing: 9) {
                            Image(systemName: summary?.security == true ? "checkmark.shield" : "arrow.down.circle")
                                .font(.system(size: 17)).foregroundStyle(colors.text.opacity(0.8)).frame(width: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(title(phase)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(colors.text).lineLimit(1)
                                Text(subtitle(phase, summary)).font(.system(size: 11)).foregroundStyle(colors.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(expanded ? "Hide the notes" : "What’s in this update")
                    if case .found(_, let downloaded) = phase {
                        Button(downloaded ? "Restart" : "Update") { prompt.install() }
                            .buttonStyle(InkButtonStyle(colors: colors, prominent: true, compact: true))
                            .help(downloaded ? "Restart Ikago to finish the update" : "Download the update, then restart Ikago")
                    }
                }
                .padding(.horizontal, 10).frame(height: 46)
                .overlay(alignment: .bottom) { progress(phase).padding(.horizontal, 14).padding(.bottom, 6) }
                if expanded {
                    details(phase, summary)
                        .padding(.horizontal, 10).padding(.bottom, 10)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                }
            }
            .footerCard(colors, expanded: expanded)
            .footerClose(hovering && !expanded, label: "Later") { later() }
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .ikagoQuick, value: hovering)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(title(phase)), \(subtitle(phase, summary))")
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }

    private func later() {
        withAnimation(motion) {
            chrome.showsUpdateDetails = false
            prompt.later()
        }
    }

    @ViewBuilder private func details(_ phase: UpdatePrompt.Phase, _ summary: UpdateSummary?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let summary {
                KindLabel(summary: summary, colors: colors)
                if !summary.notes.isEmpty { UpdateNotesList(notes: summary.notes, colors: colors, maxHeight: 200) }
            }
            HStack(spacing: 8) {
                switch phase {
                case .found(let summary, _):
                    if !summary.security {
                        Button("Skip This Version") { chrome.showsUpdateDetails = false; prompt.skip() }
                            .buttonStyle(CardLinkButtonStyle(colors: colors))
                    }
                    Spacer(minLength: 0)
                    Button("Later") { later() }.buttonStyle(InkButtonStyle(colors: colors, compact: true))
                case .downloading:
                    Spacer(minLength: 0)
                    Button("Cancel Download") { later() }.buttonStyle(InkButtonStyle(colors: colors, compact: true))
                default:
                    Text("Signed by Ikago and checked before it installs").font(.system(size: 11)).foregroundStyle(colors.secondary)
                }
            }
        }
    }

    private func title(_ phase: UpdatePrompt.Phase) -> String {
        switch phase {
        case .found(_, let downloaded): downloaded ? "Update ready" : "Update available"
        case .downloading: "Downloading update"
        default: "Installing update"
        }
    }

    private func subtitle(_ phase: UpdatePrompt.Phase, _ summary: UpdateSummary?) -> String {
        let version = summary.map { "Ikago \($0.version)" } ?? "Ikago"
        if case .downloading(_, let fraction?) = phase { return "\(version) · \(Int((fraction * 100).rounded()))%" }
        return version
    }

    @ViewBuilder private func progress(_ phase: UpdatePrompt.Phase) -> some View {
        switch phase {
        case .downloading(_, let fraction): UpdateProgressLine(fraction: fraction, colors: colors)
        case .installing: UpdateProgressLine(fraction: nil, colors: colors)
        default: EmptyView()
        }
    }
}

/// After an update: "Ikago updated · 0.9.1" and What's New, which opens the notes over the window (`WhatsNewSheet`).
/// Closing it, or opening the notes, puts it away for good; Ikago ▸ What's New in Ikago keeps the notes.
struct UpdatedPill: View {
    let chrome: ChromeModel
    let colors: Palette
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let notes = WhatsNew.shared.notes {
            HStack(spacing: 9) {
                Image(systemName: "checkmark.circle").font(.system(size: 17)).foregroundStyle(colors.text.opacity(0.8)).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Updated").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(colors.text).lineLimit(1)
                    Text("Ikago \(notes.version)").font(.system(size: 11)).foregroundStyle(colors.secondary).lineLimit(1)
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
