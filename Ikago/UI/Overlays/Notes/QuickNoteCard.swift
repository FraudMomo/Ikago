import SwiftUI

/// One opening of the quick note: the note it writes, and the page it was opened on.
struct QuickNoteSession: Identifiable {
    let id = UUID().uuidString
    let url: String?
    let title: String?
    let space: String
}

/// A small floating note over the window (⌃⌘J) to jot something down: a post-it like the notes stuck on sites
/// (`StickyNoteView`), not a card. What is typed is saved into Notes at once, with the page's title and link and the Space
/// it was written in. Drag it by its top strip; it stays where it was left the next time it opens. Esc closes it; a note
/// left empty is not kept. Its whole shape takes the pointer, so nothing under it reacts.
struct QuickNoteCard: View {
    let session: QuickNoteSession
    let state: BrowserState
    let chrome: ChromeModel
    /// The room it may move in (the window's content), so it is never dragged out of reach.
    let area: CGSize
    weak var commands: BrowserCommands?
    @State private var text = ""
    @State private var color = NoteColor.yellow
    /// The note keeps the page it was opened on; the footer's button lets it go, or takes it back.
    @State private var linked = true
    @State private var translation = CGSize.zero
    @FocusState private var focused: Bool

    static let size = CGSize(width: 300, height: 236)
    /// Where it opens before it is moved: centred on the page, under the bars.
    static let top: CGFloat = 110

    private var store: NotesStore { NotesStore.store(for: state) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
        VStack(spacing: 0) {
            header
            paper
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(color.fill)
        .clipShape(shape)
        .background { CardShadow(shape: shape, color: .black.opacity(0.24), radius: 12, y: 5) }
        .contentShape(shape)
        .offset(clamped(chrome.quickNoteOffset + translation))
        .onAppear { focused = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Quick note")
    }

    /// The colored strip along the top: drags the note, and holds its controls.
    private var header: some View {
        HStack(spacing: 0) {
            Text("Quick Note").font(.system(size: 11, weight: .semibold)).foregroundStyle(NoteColor.secondaryInk)
                .padding(.leading, 10)
            Spacer(minLength: 6)
            NoteColorButton(selection: color) { color = $0 }
            NoteIconButton(symbol: "arrow.up.forward.square", help: "Open in Notes") {
                commands?.openPage(.notes)
                commands?.closeQuickNote()
            }
            NoteIconButton(symbol: "xmark", help: "Close (Esc)") { commands?.closeQuickNote() }
        }
        .padding(.trailing, 4)
        .frame(height: 30)
        .background(color.edge)
        .contentShape(Rectangle())
        .gesture(drag)
    }

    private var paper: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("Jot something down…").font(.system(size: 14)).foregroundStyle(NoteColor.secondaryInk)
                    .padding(.leading, 8 + NoteColor.editorInset.width).padding(.top, 6 + NoteColor.editorInset.height)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .font(.system(size: 14)).foregroundStyle(NoteColor.ink).scrollContentBackground(.hidden)
                .focused($focused).padding(.horizontal, 8).padding(.vertical, 6)
                .onKeyPress(.escape) { commands?.closeQuickNote(); return .handled }
                .accessibilityLabel("Note text")
        }
        .frame(maxHeight: .infinity)
        .onChange(of: text) { save() }
        .onChange(of: color) { save() }
        .onDisappear(perform: finish)
    }

    /// The page it is linked to, quietly, in the note's own ink, with a button to unlink it or link it again.
    private var footer: some View {
        let isLinked = linked && session.url != nil
        return HStack(spacing: 5) {
            Image(systemName: isLinked ? "link" : "doc").font(.system(size: 9, weight: .medium))
            Text(isLinked ? (session.title.flatMap { $0.isEmpty ? nil : $0 } ?? session.url ?? "") : "Not linked to a page")
                .font(.system(size: 10.5)).lineLimit(1).fadeTruncated()
            Spacer(minLength: 6)
            if session.url != nil {
                NoteTextButton(title: isLinked ? "Unlink" : "Link to Page",
                               help: isLinked ? "Keep the note without this page" : "Link the note to this page again") {
                    linked.toggle()
                }
            }
        }
        .foregroundStyle(NoteColor.secondaryInk)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 12).padding(.trailing, 6).padding(.bottom, 6).padding(.top, 2)
        .onChange(of: linked) { save() }
    }

    // MARK: Moving

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { translation = $0.translation }
            .onEnded { _ in
                chrome.quickNoteOffset = clamped(chrome.quickNoteOffset + translation)
                translation = .zero
            }
    }

    /// Within the window: it opens centred at `top`, and keeps at least its strip in the room.
    private func clamped(_ offset: CGSize) -> CGSize {
        let half = max(0, (area.width - Self.size.width) / 2)
        let up = Self.top - 8, down = max(0, area.height - Self.top - Self.size.height - 8)
        return CGSize(width: min(max(offset.width, -half), half), height: min(max(offset.height, -up), down))
    }

    // MARK: Saving

    /// The note is made with the first words typed, then follows every change.
    private func save() {
        if store.note(session.id) == nil {
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            store.add(Note(id: session.id, text: text, color: color.rawValue, space: session.space,
                           url: linked ? session.url : nil, title: linked ? session.title : nil))
        } else {
            store.update(session.id) {
                $0.text = text
                $0.color = color.rawValue
                $0.url = linked ? session.url : nil
                $0.title = linked ? session.title : nil
            }
        }
    }

    private func finish() {
        if store.note(session.id)?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true { store.remove(session.id) }
        store.saveNow()
    }
}

private extension CGSize {
    static func + (a: CGSize, b: CGSize) -> CGSize { CGSize(width: a.width + b.width, height: a.height + b.height) }
}
