import SwiftUI

/// A note stuck on a site: a post-it over the page, drawn by Ikago (never part of the page). Drag its header to move it
/// within the page area; Collapse shrinks it to a small tab at the page's edge. It takes the pointer only where its own
/// shape is.
struct StickyNoteView: View {
    let noteID: String
    let store: NotesStore
    let area: CGSize
    let chrome: ChromeModel
    weak var commands: BrowserCommands?
    @State private var translation = CGSize.zero
    @State private var hovering = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let note = store.note(noteID), let sticky = note.sticky {
            let size = StickyLayout.size(collapsed: sticky.collapsed, in: area)
            let origin = StickyLayout.origin(of: sticky, in: area)
            Group {
                if sticky.collapsed { tab(note, sticky) } else { paper(note, sticky) }
            }
            .frame(width: size.width, height: size.height)
            .offset(x: origin.x + translation.width, y: origin.y + translation.height)
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .animation(reduceMotion ? nil : .ikago, value: sticky.collapsed)
            .onChange(of: chrome.focusStickyID, initial: true) { _, id in
                guard id == noteID, !sticky.collapsed else { return }
                focused = true
                chrome.focusStickyID = nil
            }
        }
    }

    // MARK: Expanded

    private func paper(_ note: Note, _ sticky: StickyPlacement) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
        return VStack(spacing: 0) {
            header(note, sticky)
            ZStack(alignment: .topLeading) {
                if note.text.isEmpty {
                    Text("Write a note…").font(.system(size: 13)).foregroundStyle(NoteColor.secondaryInk)
                        .padding(.leading, 6 + NoteColor.editorInset.width).padding(.top, 4 + NoteColor.editorInset.height)
                        .allowsHitTesting(false)
                }
                TextEditor(text: Binding(get: { note.text }, set: { text in store.update(noteID) { $0.text = text } }))
                    .font(.system(size: 13)).foregroundStyle(NoteColor.ink).scrollContentBackground(.hidden)
                    .focused($focused).padding(.horizontal, 6).padding(.vertical, 4)
                    .onExitCommand { focused = false; commands?.focusPage() }
                    .accessibilityLabel("Sticky note on \(AddressResolver.hostname(note.url ?? ""))")
            }
        }
        .background(shape.fill(note.noteColor.fill))
        .background { CardShadow(shape: shape, color: .black.opacity(0.22), radius: 9, y: 4) }
        .contentShape(shape)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
    }

    private func header(_ note: Note, _ sticky: StickyPlacement) -> some View {
        let controls = hovering || focused
        return ZStack {
            Text(sticky.wholeSite ? (note.site.map(AddressResolver.hostname) ?? "") : "This page only")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(NoteColor.secondaryInk).lineLimit(1)
                .opacity(controls ? 0 : 1).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 10)
            HStack(spacing: 0) {
                NoteColorButton(selection: note.noteColor) { color in store.update(noteID) { $0.color = color.rawValue } }
                NoteIconButton(symbol: sticky.wholeSite ? "globe" : "doc",
                               help: sticky.wholeSite ? "On Every Page of This Site. Click for This Page Only" : "On This Page Only. Click for Every Page of This Site") {
                    store.update(noteID, edit: false) { $0.sticky?.wholeSite.toggle() }
                }
                NoteIconButton(symbol: "arrow.up.forward.square", help: "Open in Notes") { commands?.openPage(.notes) }
                NoteIconButton(symbol: "trash", help: "Delete Note") { withAnimation(reduceMotion ? nil : .ikago) { store.remove(noteID) } }
                Spacer(minLength: 0)
            }
            .padding(.leading, 4).opacity(controls ? 1 : 0).allowsHitTesting(controls)
            HStack {
                Spacer()
                NoteIconButton(symbol: "minus", help: "Collapse to the Edge") { collapse(true) }
            }.padding(.trailing, 4)
        }
        .frame(height: 28).frame(maxWidth: .infinity)
        .background(note.noteColor.edge)
        .contentShape(Rectangle())
        .gesture(drag(sticky))
        .animation(reduceMotion ? nil : .ikagoQuick, value: controls)
    }

    // MARK: Collapsed

    private func tab(_ note: Note, _ sticky: StickyPlacement) -> some View {
        let left = sticky.x < 0.5
        let shape = UnevenRoundedRectangle(topLeadingRadius: left ? 0 : Radius.control, bottomLeadingRadius: left ? 0 : Radius.control,
                                           bottomTrailingRadius: left ? Radius.control : 0, topTrailingRadius: left ? Radius.control : 0,
                                           style: .continuous)
        return Image(systemName: "note.text").font(.system(size: 12, weight: .medium)).foregroundStyle(NoteColor.ink.opacity(0.7))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(shape.fill(note.noteColor.edge))
            .background { CardShadow(shape: shape, color: .black.opacity(0.2), radius: 6, x: left ? 1 : -1, y: 2) }
            .scaleEffect(hovering ? 1.06 : 1, anchor: left ? .leading : .trailing)
            .animation(reduceMotion ? nil : .ikagoQuick, value: hovering)
            .contentShape(shape)
            .onHover { hovering = $0 }
            .onTapGesture { collapse(false) }
            .gesture(drag(sticky))
            .help("\(note.headline). Click to Open")
            .accessibilityLabel("Sticky note: \(note.headline)")
            .accessibilityHint("Opens the note")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { collapse(false) }
    }

    private func collapse(_ collapsed: Bool) {
        store.update(noteID, edit: false) { $0.sticky?.collapsed = collapsed }
        if !collapsed { chrome.focusStickyID = noteID }
    }

    // MARK: Moving

    private func drag(_ sticky: StickyPlacement) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(StickyNotesLayer.space))
            .onChanged { value in
                let size = StickyLayout.size(collapsed: sticky.collapsed, in: area)
                let origin = StickyLayout.origin(of: sticky, in: area)
                // Within the page area, and a collapsed tab along its edge only.
                let x = sticky.collapsed ? 0 : min(max(value.translation.width, -origin.x), area.width - size.width - origin.x)
                let y = min(max(value.translation.height, -origin.y), area.height - size.height - origin.y)
                translation = CGSize(width: x, height: y)
            }
            .onEnded { _ in
                let origin = StickyLayout.origin(of: sticky, in: area)
                let moved = CGPoint(x: origin.x + translation.width, y: origin.y + translation.height)
                store.update(noteID, edit: false) { $0.sticky = StickyLayout.placement(dragging: sticky, to: moved, in: area) }
                translation = .zero
            }
    }
}
