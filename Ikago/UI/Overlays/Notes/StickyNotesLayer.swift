import SwiftUI

/// The notes stuck on the active tab's site, over the page area (an overlay of the page card, above both engines). The
/// layer itself draws and catches nothing: only a note's own shape takes the pointer, so the page is reached everywhere
/// else.
struct StickyNotesLayer: View {
    static let space = "stickyNotes"
    let state: BrowserState
    let chrome: ChromeModel
    weak var commands: BrowserCommands?

    var body: some View {
        let store = NotesStore.store(for: state)
        let notes = state.activeTab.map { store.stickies(on: $0.url) } ?? []
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                ForEach(notes) { note in
                    StickyNoteView(noteID: note.id, store: store, area: geometry.size, chrome: chrome, commands: commands)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .coordinateSpace(name: Self.space)
        }
    }
}
