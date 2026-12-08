import AppKit
import SwiftUI

/// Magnify's window is a transparent child of the browser window, so they share coordinates. The window server
/// gives it the pointer only where it draws. The two wider sidebars live in the browser window for active Liquid Glass.
@MainActor
final class RailOverlay {
    private let panel: RailOverlayPanel
    private weak var parent: NSWindow?
    private var observers: [NSObjectProtocol] = []

    init<Content: View>(parent: NSWindow, content: Content) {
        self.parent = parent
        panel = RailOverlayPanel(contentRect: parent.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        panel.appearanceSource = parent
        let host = RailOverlayHost(rootView: content)
        host.sizingOptions = []
        panel.contentView = host
        let center = NotificationCenter.default
        for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didEnterFullScreenNotification,
                     NSWindow.didExitFullScreenNotification, NSWindow.didChangeScreenNotification] {
            observers.append(center.addObserver(forName: name, object: parent, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.fit() }
            })
        }
    }

    /// Puts the window in place over the browser window, invisible and letting the pointer through, so it has drawn
    /// before it shows. It stays there once it has been needed: showing is then only its alpha.
    func prepare() {
        guard let parent, panel.parent == nil, parent.isVisible else { return }
        fit()
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        parent.addChildWindow(panel, ordered: .above)
        panel.orderFront(nil)
    }

    /// Shows the effects' window, or hides it (invisible, the pointer going through).
    func show(_ shown: Bool) {
        if shown {
            prepare()
            fit()
            panel.alphaValue = 1
        } else if isShown {
            // What the overlay covered (the rail's own icons, back in this update) is drawn and committed first: the
            // window's alpha reaches the window server at once, the views' changes only when the transaction commits,
            // so hidden first there was a frame with neither and the icons blinked.
            parent?.displayIfNeeded()
            CATransaction.flush()
            panel.alphaValue = 0
            panel.ignoresMouseEvents = true
        }
    }

    /// Lets the pointer through to the browser window everywhere, or (false) takes it where the effects draw.
    func passThrough(_ through: Bool) {
        if panel.ignoresMouseEvents != through { panel.ignoresMouseEvents = through }
    }

    var isShown: Bool { panel.parent != nil && panel.isVisible && panel.alphaValue > 0 }

    /// The window server routes the pointer to the overlay rather than the browser window under it.
    var takesPointer: Bool { panel.parent != nil && panel.isVisible && !panel.ignoresMouseEvents }

    private func fit() {
        guard let parent, panel.frame != parent.frame else { return }
        panel.setFrame(parent.frame, display: false)
    }
}

/// Takes the first click: the overlay is never the key window, and a click on it is always meant for what it shows.
private final class RailOverlayHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Never key or main: the browser window keeps the focus while the effects are used.
final class RailOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // SPI: AppKit draws a window that isn't key as inactive, and Liquid Glass inactive is flat and grey with a dark rim.
    // This window is never key, yet it is part of the browser window under it: it looks active exactly when that does.
    // Overrides only: should AppKit stop asking, the islands are drawn inactive again, nothing else changes.
    @objc func _hasActiveAppearance() -> Bool { parentLooksActive }
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { parentLooksActive }

    private var parentLooksActive: Bool {
        #if DEBUG
        if Self.looksActiveForChecks { return true }
        #endif
        return NSApp.isActive && parent?.isKeyWindow == true
    }

    #if DEBUG
    /// Test runs are in the background, where nothing looks active: pictures of the islands as they look in use.
    nonisolated(unsafe) static var looksActiveForChecks = false
    #endif
}
