import SwiftUI

/// What an update changes, one bullet each, from BUILDS.md: on the update card and in the release notes sheets.
struct UpdateNotesList: View {
    let notes: [String]
    let colors: Palette
    var maxHeight: CGFloat = 180

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(notes.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(colors.tertiary).frame(width: 4, height: 4).offset(y: -2)
                        Text((try? AttributedString(markdown: line)) ?? AttributedString(line))
                            .font(.system(size: 12)).foregroundStyle(colors.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .modalInset(colors)
        .tint(colors.text)
    }
}

/// "Security update · Chromium 156.0.8078.96", or "New in Ikago": monochrome, like the rest of the card.
struct KindLabel: View {
    let summary: UpdateSummary
    let colors: Palette

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: summary.security ? "checkmark.shield" : "sparkles").foregroundStyle(colors.secondary)
            Text(summary.kind).foregroundStyle(colors.text.opacity(0.85))
            if let chromium = summary.chromium, summary.security {
                Text("· Chromium \(chromium)").foregroundStyle(colors.secondary)
            }
        }
        .font(.system(size: 11.5, weight: .medium))
    }
}

/// A thin line: filled to `fraction`, or (unknown) a short piece sliding along it, still under Reduce Motion.
struct UpdateProgressLine: View {
    let fraction: Double?
    let colors: Palette
    var height: CGFloat = 2
    @State private var slide = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(colors.text.opacity(0.1))
                if let fraction {
                    Capsule().fill(colors.ink).frame(width: width * min(1, max(0.02, fraction)))
                        .animation(.ikagoQuick, value: fraction)
                } else {
                    Capsule().fill(colors.ink).frame(width: width * 0.3)
                        .offset(x: reduceMotion ? width * 0.35 : slide ? width * 0.7 : 0)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: slide)
                        .onAppear { slide = true }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A release's notes over the window, roomy enough for a big release: the version, what kind of update it is, every
/// note, and the actions. What's New and the notes of an update on offer both use it.
struct ReleaseNotesSheet<Footer: View>: View {
    let title: String
    let subtitle: String
    let summary: UpdateSummary
    let palette: Palette
    let close: () -> Void
    @ViewBuilder let footer: () -> Footer
    private var colors: Palette { palette.card }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            CardHeader(title: title, subtitle: subtitle, colors: colors, close: close) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 26, height: 26)
            }
            KindLabel(summary: summary, colors: colors)
            if summary.notes.isEmpty {
                Text("This update brings fixes and improvements.").font(.system(size: 12)).foregroundStyle(colors.secondary)
            } else {
                UpdateNotesList(notes: summary.notes, colors: colors, maxHeight: 420)
            }
            footer()
        }
        .padding(20)
        .frame(width: 480)
        .modalSurface(colors)
        .onExitCommand(perform: close)
    }
}

/// What's New in Ikago: the notes of the update that brought the running version.
struct WhatsNewSheet: View {
    let notes: WhatsNew.Notes
    let palette: Palette
    let close: () -> Void

    var body: some View {
        ReleaseNotesSheet(title: "What’s new in Ikago \(notes.version)", subtitle: "Ikago updated itself to this version",
                          summary: notes.summary, palette: palette, close: close) {
            CardActions {
                Button("Done", action: close).buttonStyle(InkButtonStyle(colors: palette.card, prominent: true)).keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// The notes of the update on offer, from its card in the sidebar's footer or Settings ▸ About, with what can be done
/// with it now: Update (downloads in the background), Restart once it is ready, or Later. With the card put away
/// (Later), Update checks again, which brings the card back.
struct UpdateNotesSheet: View {
    let prompt: UpdatePrompt
    let summary: UpdateSummary
    let palette: Palette
    let close: () -> Void
    private var colors: Palette { palette.card }
    private var phase: UpdatePrompt.Phase? { prompt.phase }

    var body: some View {
        ReleaseNotesSheet(title: "Ikago \(summary.version)", subtitle: subtitle, summary: summary, palette: palette, close: close) {
            switch phase {
            case nil:
                CardActions {
                    Button("Done", action: close).buttonStyle(InkButtonStyle(colors: colors))
                    if let page = summary.downloadPage {
                        Button("Download") { close(); NSWorkspace.shared.open(page) }
                            .buttonStyle(InkButtonStyle(colors: colors, prominent: true)).keyboardShortcut(.defaultAction)
                    } else {
                        Button("Update") { close(); AppUpdates.shared.checkForUpdates(nil) }
                            .buttonStyle(InkButtonStyle(colors: colors, prominent: true)).keyboardShortcut(.defaultAction)
                            .disabled(!AppUpdates.shared.canCheck)
                    }
                }
            case .found(_, let ready):
                CardActions {
                    if !summary.security && !ready {
                        Button("Skip This Version") { close(); prompt.skip() }.buttonStyle(CardLinkButtonStyle(colors: colors))
                    }
                } trailing: {
                    Button("Later") { close(); withAnimation(.ikago) { prompt.later() } }.buttonStyle(InkButtonStyle(colors: colors))
                    Button(ready ? "Restart" : "Update") { close(); prompt.install() }
                        .buttonStyle(InkButtonStyle(colors: colors, prominent: true)).keyboardShortcut(.defaultAction)
                }
            case .downloading(_, let fraction):
                HStack(spacing: 12) {
                    UpdateProgressLine(fraction: fraction, colors: colors, height: 4)
                    Button("Cancel Download") { close(); withAnimation(.ikago) { prompt.later() } }.buttonStyle(InkButtonStyle(colors: colors))
                }
            default:
                UpdateProgressLine(fraction: nil, colors: colors, height: 4)
            }
        }
    }

    private var subtitle: String {
        switch phase {
        case nil: "Downloads in the background. Nothing closes until you restart."
        case .found(_, true): "Downloaded. Restart Ikago to install it, or it installs when you quit."
        case .found: "Downloads in the background. Nothing closes until you restart."
        case .downloading(_, let fraction?): "Downloading… \(Int((fraction * 100).rounded()))%"
        case .downloading: "Downloading…"
        default: "Installing…"
        }
    }
}
