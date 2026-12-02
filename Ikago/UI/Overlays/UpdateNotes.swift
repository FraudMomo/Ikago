import SwiftUI

/// What an update changes, one bullet each, from BUILDS.md: on the update card, in the sidebar's update card when it
/// opens, and in What's New.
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

/// A 2 pt line: filled to `fraction`, or (unknown) a short piece sliding along it, still under Reduce Motion.
struct UpdateProgressLine: View {
    let fraction: Double?
    let colors: Palette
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
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

/// What's New in Ikago: the notes of the update that brought the running version, over the window.
struct WhatsNewSheet: View {
    let notes: WhatsNew.Notes
    let palette: Palette
    let close: () -> Void
    private var colors: Palette { palette.card }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            CardHeader(title: "What’s new in Ikago \(notes.version)", subtitle: "Ikago updated itself to this version", colors: colors, close: close) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 26, height: 26)
            }
            KindLabel(summary: notes.summary, colors: colors)
            if notes.notes.isEmpty {
                Text("This update brings fixes and improvements.").font(.system(size: 12)).foregroundStyle(colors.secondary)
            } else {
                UpdateNotesList(notes: notes.notes, colors: colors, maxHeight: 360)
            }
            CardActions {
                Button("Done", action: close).buttonStyle(InkButtonStyle(colors: colors, prominent: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .modalSurface(colors)
        .onExitCommand(perform: close)
    }
}
