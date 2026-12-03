import AppKit
import SwiftUI

/// The update card at the top right of the frontmost window (`AppUpdateDriver`): the answer to Ikago ▸ Check for
/// Updates… (checking, up to date, couldn't check), an update this copy must download by hand, and, where the window
/// has no sidebar footer for it, an update that is found, downloading or installing.
struct UpdateCard: View {
    let prompt: UpdatePrompt
    let phase: UpdatePrompt.Phase
    let palette: Palette
    private var colors: Palette { palette.card }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: title, subtitle: detail, colors: colors, close: { withAnimation(.ikago) { prompt.later() } }, closeLabel: "Later") {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 26, height: 26)
            }
            if let summary, case .found = phase {
                KindLabel(summary: summary, colors: colors)
                if !summary.notes.isEmpty { UpdateNotesList(notes: summary.notes, colors: colors) }
            }
            if case .downloading(_, let fraction) = phase { UpdateProgressLine(fraction: fraction, colors: colors) }
            if case .installing = phase { UpdateProgressLine(fraction: nil, colors: colors) }
            buttons
        }
        .padding(ModalMetrics.padding)
        .frame(width: ModalMetrics.promptWidth)
        .foregroundStyle(colors.text)
        .modalSurface(colors)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .task(id: isUpToDate) {
            // "Up to date" answers a check the person asked for, then goes by itself.
            // Only if it is still the answer on screen: a cancelled wait (the card went, another phase came) does nothing.
            guard isUpToDate, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            withAnimation(.ikago) { prompt.later() }
        }
    }

    private var summary: UpdateSummary? { UpdatePrompt.summary(of: phase) }

    private var isUpToDate: Bool { if case .upToDate = phase { true } else { false } }

    private var title: String {
        let version = summary.map { "Ikago \($0.version)" } ?? "The update"
        switch phase {
        case .checking: return "Checking for updates…"
        case .found(let found, _) where found.downloadPage != nil: return "\(version) needs a new download"
        case .found(_, let downloaded): return downloaded ? "\(version) is ready" : "\(version) is available"
        case .downloading: return "Downloading \(version)…"
        case .installing: return "Installing \(version)…"
        case .upToDate: return "Ikago is up to date"
        case .failed: return "Ikago couldn’t check for updates"
        }
    }

    private var detail: String? {
        switch phase {
        case .checking: "Looking for a newer release"
        case .downloading, .installing: "Signed by Ikago and checked before it installs"
        case .upToDate: "You have the latest version, \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")"
        case .failed(let message): message
        case .found(_, let downloaded): downloaded ? "Restart to install it, or it installs when you quit" : "Downloads in the background; you restart when ready"
        }
    }

    @ViewBuilder private var buttons: some View {
        switch phase {
        case .found(let summary, _) where summary.downloadPage != nil:
            CardActions {
                Button("Later") { withAnimation(.ikago) { prompt.later() } }.buttonStyle(InkButtonStyle(colors: colors))
                Button("Download") { if let page = summary.downloadPage { prompt.download(page) } }
                    .buttonStyle(InkButtonStyle(colors: colors, prominent: true))
                    .help("Opens the release page on GitHub")
            }
        case .found(let summary, let downloaded):
            CardActions {
                if !summary.security { Button("Skip This Version") { prompt.skip() }.buttonStyle(CardLinkButtonStyle(colors: colors)) }
            } trailing: {
                Button("Later") { withAnimation(.ikago) { prompt.later() } }.buttonStyle(InkButtonStyle(colors: colors))
                Button(downloaded ? "Restart" : "Update") { prompt.install() }.buttonStyle(InkButtonStyle(colors: colors, prominent: true))
            }
        case .checking, .downloading:
            CardActions { Button("Cancel") { withAnimation(.ikago) { prompt.later() } }.buttonStyle(InkButtonStyle(colors: colors)) }
        case .failed:
            CardActions { Button("OK") { withAnimation(.ikago) { prompt.later() } }.buttonStyle(InkButtonStyle(colors: colors, prominent: true)) }
        case .installing, .upToDate:
            EmptyView()
        }
    }
}

extension UpdatePrompt {
    /// The update a phase is about, if it names one.
    static func summary(of phase: Phase) -> UpdateSummary? {
        switch phase {
        case .found(let summary, _): summary
        case .downloading(let summary, _), .installing(let summary): summary
        default: nil
        }
    }
}
