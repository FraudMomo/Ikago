import SwiftUI

/// The post-it colors of notes: the cards on the Notes page, the notes stuck over a site and the quick note. They are paper,
/// so they stay light in dark mode too, with dark ink, whatever color the Space is.
enum NoteColor: String, CaseIterable, Identifiable {
    case yellow, pink, blue, green, lavender
    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    var fill: Color {
        switch self {
        case .yellow: Color(hex: 0xFFE98A)
        case .pink: Color(hex: 0xFFC2D1)
        case .blue: Color(hex: 0xBCE0FF)
        case .green: Color(hex: 0xC5EDB4)
        case .lavender: Color(hex: 0xDACBFF)
        }
    }

    /// A step darker than the paper: its header, and the small tab a collapsed note shrinks to.
    var edge: Color {
        switch self {
        case .yellow: Color(hex: 0xF5D95A)
        case .pink: Color(hex: 0xF5A3BA)
        case .blue: Color(hex: 0x91C8F5)
        case .green: Color(hex: 0xA0DB8A)
        case .lavender: Color(hex: 0xBFA9F5)
        }
    }

    static let ink = Color(hex: 0x2B2A24)
    /// Where a `TextEditor` draws its first line inside its frame (its text view's line padding, and its inset from the
    /// top): a placeholder over an empty editor sits there, or it showed lower than the caret and the text.
    static let editorInset = CGSize(width: 4.5, height: 0)
    static let secondaryInk = Color(hex: 0x2B2A24).opacity(0.55)
}

/// A note's color button: opens the five colors as dots.
struct NoteColorButton: View {
    let selection: NoteColor
    let choose: (NoteColor) -> Void
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        Button { open.toggle() } label: {
            Circle().fill(selection.fill).overlay(Circle().strokeBorder(NoteColor.ink.opacity(0.3), lineWidth: 1))
                .frame(width: 12, height: 12).frame(width: 22, height: 22)
                .background(Circle().fill(NoteColor.ink.opacity(hovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Note Color")
        .accessibilityLabel("Note color, \(selection.name)")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            HStack(spacing: 8) {
                ForEach(NoteColor.allCases) { color in
                    NoteColorDot(color: color, selected: color == selection) { choose(color); open = false }
                }
            }.padding(10)
        }
    }
}

private struct NoteColorDot: View {
    let color: NoteColor
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Circle().fill(color.fill)
                .overlay(Circle().strokeBorder(Color.primary.opacity(selected ? 0.7 : 0.18), lineWidth: selected ? 2 : 1))
                .frame(width: 20, height: 20)
                .scaleEffect(hovering ? 1.12 : 1)
                .animation(.ikagoQuick, value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(color.name)
        .accessibilityLabel("\(color.name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
