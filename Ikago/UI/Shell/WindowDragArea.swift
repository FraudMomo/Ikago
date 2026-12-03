import AppKit
import SwiftUI

/// Empty chrome you can grab: drag to move the window, double-click to zoom it (like a titlebar).
/// An AppKit view placed behind a bar's content, so only clicks that reach it (empty space) move the window.
/// With `onClick` it sits over something that is also clickable (the address field at rest): a press that moves
/// `PageWindowGrab.slop` points drags the window, one that doesn't is a click.
struct WindowDragArea: FillingViewRepresentable {
    var onClick: (() -> Void)?

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) { view.onClick = onClick }

    final class DragView: NSView {
        var onClick: (() -> Void)?
        /// Where a press that may still be a click began.
        private var pressStart: NSPoint?

        override var isFlipped: Bool { true }

        // A press can't move the window (see `BrowserWindow.isMovable`), so nothing else can start a
        // drag. Here it can, just for the system drag: edge tiling, snapping and Option-arrange all
        // work, as in a native title bar.
        override func mouseDown(with event: NSEvent) {
            if onClick != nil, event.clickCount == 1 {
                pressStart = event.locationInWindow
                return
            }
            window?.dragFromEmptyChrome(with: event)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start = pressStart, let window else { return }
            let point = event.locationInWindow
            guard hypot(point.x - start.x, point.y - start.y) > PageWindowGrab.slop else { return }
            pressStart = nil
            window.dragFromEmptyChrome(with: event)
        }

        override func mouseUp(with event: NSEvent) {
            guard pressStart != nil else { return }
            pressStart = nil
            onClick?()
        }
    }
}

extension NSWindow {
    /// A press on empty chrome moves the window (a double-click zooms it), as on a native title bar. Inside a child window
    /// over the browser window (the icon rail's Expand), the browser window moves.
    func dragFromEmptyChrome(with event: NSEvent) {
        let target = parent ?? self
        if event.clickCount == 2 { target.zoom(nil); return }
        target.isMovable = true
        target.performDrag(with: event)
        target.isMovable = false
    }
}
