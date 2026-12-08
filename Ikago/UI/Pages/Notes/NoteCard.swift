import SwiftUI

/// A note on the Notes page: a post-it. Click its text to edit in place; the page it was written on, its Space and its date
/// sit at the foot; its actions show on hover and in its context menu.
struct NoteCard: View {
    let note: Note
    let store: NotesStore
    let space: SpaceProfile?
    @Binding var editingID: String?
    let pick: (String) -> Void
    weak var commands: BrowserCommands?
    @State private var hovering = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var editing: Bool { editingID == note.id }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.card, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
            Spacer(minLength: 0)
            footer
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: editing ? 260 : 220, alignment: .topLeading)
        .background(shape.fill(note.noteColor.fill))
        .background { CardShadow(shape: shape, color: .black.opacity(hovering ? 0.2 : 0.12), radius: hovering ? 10 : 6, y: hovering ? 4 : 2) }
        .overlay(alignment: .topTrailing) { actions }
        .contentShape(shape)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .ikagoQuick, value: hovering)
        .contextMenu { menu }
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Note: \(note.headline)")
    }

    @ViewBuilder private var content: some View {
        if editing {
            TextEditor(text: Binding(get: { note.text }, set: { text in store.update(note.id) { $0.text = text } }))
                .font(.system(size: 13)).foregroundStyle(NoteColor.ink).scrollContentBackground(.hidden)
                .focused($focused).padding(.horizontal, -5).padding(.top, -2)
                .onAppear { focused = true }
                .onChange(of: focused) { _, now in if !now { finishEditing() } }
                .onKeyPress(.escape) { focused = false; return .handled }
                .accessibilityLabel("Note text")
        } else {
            Group {
                if note.text.isEmpty {
                    Text("Empty note").foregroundStyle(NoteColor.secondaryInk)
                } else {
                    Text(NoteText.attributed(note.text)).foregroundStyle(NoteColor.ink).tint(Color(hex: 0x1D5FB8))
                }
            }
            .font(.system(size: 13)).lineLimit(8).frame(maxWidth: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture { editingID = note.id }
            .environment(\.openURL, OpenURLAction { url in
                if let tag = NoteText.tag(of: url) { pick(tag) } else { commands?.openInNewTab(url.absoluteString) }
                return .handled
            })
            .help("Click to Edit")
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if note.sticky != nil {
                Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(NoteColor.secondaryInk)
                    .help("Stuck on \(note.sticky?.wholeSite == false ? "this page" : "every page of the site")")
                    .accessibilityLabel("Stuck on the site")
            }
            if let url = note.url {
                Button { commands?.openInNewTab(url) } label: {
                    Text(note.title.flatMap { $0.isEmpty ? nil : $0 } ?? AddressResolver.hostname(url))
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(NoteColor.ink.opacity(0.7)).lineLimit(1).fadeTruncated()
                }
                .buttonStyle(.plain).help("Open \(url)").accessibilityLabel("Open the page: \(note.title ?? url)")
            }
            Spacer(minLength: 4)
            if let space {
                Image(systemName: space.symbol).font(.system(size: 10)).foregroundStyle(NoteColor.secondaryInk)
                    .help("Written in \(space.name)").accessibilityLabel("Space \(space.name)")
            }
            if note.modified > 0 {
                Text(Date(timeIntervalSince1970: note.modified), format: .relative(presentation: .named))
                    .font(.system(size: 10)).foregroundStyle(NoteColor.secondaryInk).lineLimit(1)
            }
        }
        .frame(height: 16)
    }

    /// On hover, over the card's corner.
    private var actions: some View {
        HStack(spacing: 0) {
            NoteColorButton(selection: note.noteColor) { color in store.update(note.id) { $0.color = color.rawValue } }
            if note.url != nil { NoteIconButton(symbol: note.sticky == nil ? "pin" : "pin.slash", help: stickHelp, action: toggleSticky) }
            NoteIconButton(symbol: "trash", help: "Delete Note") { delete() }
        }
        .padding(6).opacity(hovering || editing ? 1 : 0).allowsHitTesting(hovering || editing)
    }

    private var stickHelp: String { note.sticky == nil ? "Stick on This Site" : "Take Off the Site" }

    @ViewBuilder private var menu: some View {
        Button("Edit") { editingID = note.id }
        if let url = note.url { Button("Open Page") { commands?.openInNewTab(url) } }
        if note.url != nil { Button(stickHelp, action: toggleSticky) }
        Menu("Color") {
            ForEach(NoteColor.allCases) { color in
                Button(color.name) { store.update(note.id) { $0.color = color.rawValue } }
            }
        }
        Button("Copy Text") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(note.text, forType: .string)
        }
        Divider()
        Button("Delete Note", role: .destructive) { delete() }
    }

    private func toggleSticky() {
        store.update(note.id, edit: false) { $0.sticky = $0.sticky == nil ? StickyPlacement() : nil }
    }

    private func delete() { withAnimation(reduceMotion ? nil : .ikago) { store.remove(note.id) } }

    /// Leaving a note empty takes it away, as a scrap of paper nobody wrote on.
    private func finishEditing() {
        if editingID == note.id { editingID = nil }
        if note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { store.remove(note.id) }
    }
}
