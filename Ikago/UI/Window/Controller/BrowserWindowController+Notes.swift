import AppKit
import SwiftUI

/// Notes from the window: the quick note over the page, and notes stuck on a site (`StickyNotesLayer`).
extension BrowserWindowController {
    /// Opens the quick note for the page in front, or closes it (⌃⌘J).
    @objc func showQuickNote(_ sender: Any?) {
        if chrome.quickNote != nil { closeQuickNote(); return }
        chrome.showPalette = false
        let tab = state.activeTab
        let address = tab.flatMap { Note.page(of: $0.url) }
        withAnimation(.ikago) {
            chrome.quickNote = QuickNoteSession(url: address, title: address == nil ? nil : tab?.displayTitle,
                                                space: state.activeSpaceID.uuidString)
        }
    }

    func closeQuickNote() {
        guard chrome.quickNote != nil else { return }
        withAnimation(.ikago) { chrome.quickNote = nil }
        focusPage()
    }

    /// Sticks a new note on the site in front, and gives it the keyboard (⌥⇧⌘J).
    @objc func stickNoteOnSite(_ sender: Any?) {
        guard let tab = state.activeTab, let address = Note.page(of: tab.url) else { return }
        let store = NotesStore.store(for: state)
        // Each one on the page starts a little below and to the left of the last, so none hides another.
        let step = Double(store.stickies(on: address).count % 5)
        let note = Note(color: nil, space: state.activeSpaceID.uuidString, url: address, title: tab.displayTitle,
                        sticky: StickyPlacement(x: 0.78 - 0.05 * step, y: 0.1 + 0.08 * step))
        withAnimation(.ikago) { _ = store.add(note) }
        chrome.focusStickyID = note.id
    }

    func openNotes(in space: UUID) {
        withAnimation(.ikago) { state.switchSpace(space) }
        openPage(.notes)
    }

    func focusPage() { activeController?.focus() }
}
