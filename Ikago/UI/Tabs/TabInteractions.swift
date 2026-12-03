import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Tab interactions
extension View {
    /// Dropping a tab on empty bar space moves it to the end, out of its folder (and split group); a group goes to the end
    /// of the row, after the last tab.
    func stripDrop(state: BrowserState, chrome: ChromeModel) -> some View {
        onDrop(of: [.ikagoTab, .ikagoGroup], isTargeted: nil) { providers, _ in
            // A tab drag can report the group type too: only a group being dragged is one.
            if chrome.draggingFolderID != nil,
               let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.ikagoGroup.identifier) }) {
                GroupDrag.load(provider) { id in
                    chrome.endFolderDrag()
                    withAnimation(.ikago) { state.placeFolderAtEnd(id) }
                }
                return true
            }
            guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.ikagoTab.identifier) }) else { return false }
            chrome.endTabDrag()
            TabDrag.load(provider, into: state) { id in
                guard state.tab(id) != nil else { return }
                withAnimation(.ikago) {
                    state.separate(id)
                    state.move(id, before: nil, pinned: false, folderID: nil)
                }
            }
            return true
        }
    }

    /// Click to select, right-click menu, drag to reorder or split.
    @ViewBuilder
    func tabInteractions(_ tab: TabItem, state: BrowserState, chrome: ChromeModel, commands: BrowserCommands?, drags: Bool = true,
                         beforeClose: @escaping () -> Void = { }) -> some View {
        let base = contextMenu { TabContextMenu(tab: tab, state: state, commands: commands) }
            .onMiddleClick { beforeClose(); withAnimation(.ikago) { commands?.closeTab(tab.id) } }
        if drags {
            base.onDrag {
                chrome.beginTabDrag(tab.id)
                return TabDrag.provider(tab.id)
            } preview: {
                TabDragPreview(tab: tab, colors: state.palette, count: chrome.selectedTabIDs.contains(tab.id) ? chrome.selectedTabIDs.count : 1)
            }
            .travellingWithDrag(tab.id, chrome: chrome)
            .tabDropTarget(tab, axis: .horizontal, state: state, chrome: chrome)
        } else {
            base.tabDropTarget(tab, axis: .horizontal, state: state, chrome: chrome)
        }
    }
}

// MARK: - Middle click
extension View {
    /// Middle-click (the wheel button) runs `action`. SwiftUI has no gesture for it.
    func onMiddleClick(_ action: @escaping () -> Void) -> some View {
        modifier(MiddleClick(action: action))
    }
}

extension EnvironmentValues {
    /// The view is being drawn into a picture (`ImageRenderer`, as for a lifted drag row), which can't draw AppKit
    /// views: interaction-only AppKit overlays leave themselves out, or the picture shows a placeholder over them.
    @Entry var drawsPicture = false
}

private struct MiddleClick: ViewModifier {
    let action: () -> Void
    @Environment(\.drawsPicture) private var drawsPicture

    func body(content: Content) -> some View {
        if drawsPicture { content } else { content.overlay(MiddleClickCatcher(action: action)) }
    }
}

/// Transparent overlay that only takes part in hit-testing for the extra mouse buttons, so
/// clicks, hovers and drags still reach the view underneath.
private struct MiddleClickCatcher: FillingViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> CatcherView { CatcherView() }
    func updateNSView(_ view: CatcherView, context: Context) { view.action = action }

    final class CatcherView: NSView {
        var action: () -> Void = {}

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let type = NSApp.currentEvent?.type, type == .otherMouseDown || type == .otherMouseUp else { return nil }
            return super.hitTest(point)
        }

        override func otherMouseDown(with event: NSEvent) {
            if event.buttonNumber != 2 { super.otherMouseDown(with: event) }
        }

        override func otherMouseUp(with event: NSEvent) {
            if event.buttonNumber == 2 { action() } else { super.otherMouseUp(with: event) }
        }
    }
}
