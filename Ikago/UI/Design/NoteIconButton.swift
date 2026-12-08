import SwiftUI

/// A small text button on a note's paper, in its ink, with a hover fill.
struct NoteTextButton: View {
    let title: String
    let help: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(NoteColor.ink.opacity(hovering ? 0.9 : 0.6))
                .padding(.horizontal, 7).frame(height: 20)
                .background(Capsule().fill(NoteColor.ink.opacity(hovering ? 0.12 : 0)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(title)
    }
}

/// A small icon button on a note's paper: ink on the note, a hover fill, a tooltip that is also its VoiceOver name.
struct NoteIconButton: View {
    let symbol: String
    let help: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                .foregroundStyle(NoteColor.ink.opacity(hovering ? 0.9 : 0.6))
                .frame(width: 22, height: 22)
                .background(Circle().fill(NoteColor.ink.opacity(hovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
