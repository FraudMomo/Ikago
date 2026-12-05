import AppKit

/// Full screen is macOS's own: the window gets a Space of its own, swipes between Desktops like any app, and macOS
/// handles the frame, the menu bar and the Dock. Its traffic lights are in the standard titlebar macOS slides down with
/// the menu bar, so Ikago reserves no room for them (`state.isFullScreen`): the controls beside them move to the row's
/// start, in the sidebar and the icon sidebar. The page meets the screen's edges; on a display with a camera housing,
/// macOS places the window below it.
extension BrowserWindowController {
    var browserWindow: BrowserWindow? { window as? BrowserWindow }

    /// The window's toolbar is empty: in a window it only makes the titlebar tall enough to centre the lights on the
    /// sidebar's top row. In full screen it goes, so the titlebar macOS slides down with the menu bar is its standard one.
    func windowWillEnterFullScreen(_ notification: Notification) { stayInFullScreen() }

    func windowDidEnterFullScreen(_ notification: Notification) { refitChromiumPages() }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        leaveFullScreen()
        window.toolbar?.isVisible = true
        positionTrafficLights()
    }

    /// The lights wait out macOS's exit animation unseen and fade in at their place once the window is back. During it
    /// their titlebar is the standard one, so they stood above the sidebar's top row and jumped down at the end (AppKit
    /// also sets the toolbar back to its full-screen visibility just after this call, so it can't come back sooner).
    func windowWillExitFullScreen(_ notification: Notification) {
        leaveFullScreen()
        lightsMotion.waitsForFullScreenExit = true
        positionTrafficLights()
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        window?.toolbar?.isVisible = true
        lightsMotion.waitsForFullScreenExit = false
        positionTrafficLights()
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            if let button = window?.standardWindowButton(type) { lightsMotion.fadeIn(button) }
        }
        refitChromiumPages()
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) { stayInFullScreen() }

    private func stayInFullScreen() {
        state.isFullScreen = true
        lightsMotion.waitsForFullScreenExit = false
        window?.toolbar?.isVisible = false
        positionTrafficLights()
    }

    private func leaveFullScreen() { state.isFullScreen = false }

    /// Esc reached the window while a page of it has an element fullscreen: that one leaves, the window's own full
    /// screen stays (`BrowserWindow.cancelOperation`). False when no page is in element fullscreen.
    func leaveElementFullscreen() -> Bool {
        let pages = content.controllers.values.compactMap(\.page).filter(\.isElementFullscreen)
        pages.forEach { $0.exitElementFullscreen() }
        return !pages.isEmpty
    }

    private func refitChromiumPages() {
        window?.contentView?.layoutSubtreeIfNeeded()
        for controller in content.controllers.values {
            controller.hostView.layoutSubtreeIfNeeded()
            (controller.page as? CEFWebTab)?.refitPage()
        }
    }
}
