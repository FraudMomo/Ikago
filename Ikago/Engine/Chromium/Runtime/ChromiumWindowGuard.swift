import AppKit

/// The last line of defence for "no Chromium windows": a titled Chromium window that appears
/// anyway is taken off screen. Borderless ones are left alone, because Chromium also draws
/// its menus and bubbles that way, and docked DevTools is borderless too.
@MainActor
enum ChromiumWindowGuard {
    private static var observers: [NSObjectProtocol] = []
    /// The last of Ikago's own windows to be key, which gets the keyboard back from a Chromium window that took it.
    private static weak var lastIkagoKey: NSWindow?

    static func install() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow else { return }
            MainActor.assumeIsolated { keepOutOfFullScreen(window); hideIfChromium(window); attachIfDialog(window) }
        })
        // A service page (chrome://extensions for Settings ▸ Extensions, an install) opens in a Chrome browser frame
        // that becomes key for a moment. Hidden, it would keep the keyboard: Ikago's window looked inactive, its
        // hover controls and popovers went away, and typing went nowhere. Give the keyboard straight back.
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow else { return }
            MainActor.assumeIsolated {
                if isChromiumWindow(window) {
                    if shouldHide(window) { returnKeyboard(from: window) }
                } else {
                    lastIkagoKey = window
                }
            }
        })
    }

    private static func returnKeyboard(from window: NSWindow) {
        guard let target = lastIkagoKey, target.isVisible, target !== window else { return }
        target.makeKey()
    }

    /// Every window Chromium's views draw descends from NativeWidgetMacNSWindow, including Chrome's own
    /// browser frame (`BrowserNativeWidgetWindow`), whose class name doesn't contain it.
    private static let widgetClass: AnyClass? = NSClassFromString("NativeWidgetMacNSWindow")

    static func isChromiumWindow(_ window: NSWindow) -> Bool {
        if let widgetClass, window.isKind(of: widgetClass) { return true }
        return NSStringFromClass(type(of: window)).contains("NativeWidget")
    }

    /// Chrome's browser frame, which Ikago never shows (a service such as chrome://extensions runs in one).
    static func isBrowserFrame(_ window: NSWindow) -> Bool {
        NSStringFromClass(type(of: window)).contains("BrowserNativeWidgetWindow")
    }

    /// Marks the DevTools window `DevToolsDock` has docked: the one Chromium window Ikago shows.
    static let dockedDevTools = NSUserInterfaceItemIdentifier("app.ikago.docked-devtools")

    /// Titled Chromium windows, Chrome's browser frame and Chromium's borderless Picture in Picture window (a page's own
    /// PiP button; `ChromiumPictureInPicture` shows the video in Ikago's panel instead), except docked DevTools.
    /// Borderless menus and bubbles stay.
    private static func shouldHide(_ window: NSWindow) -> Bool {
        window.identifier != dockedDevTools && isChromiumWindow(window)
            && (window.styleMask.contains(.titled) || isBrowserFrame(window) || window.title == "Picture in Picture")
    }

    /// A dialog Chromium shows for a page, such as its Sign in for a site that asks for a password. Ikago's pages have
    /// no Chrome tab to hold it, so Chromium shows it as a window of its own, only placed over Ikago's window: borderless,
    /// at the normal level and titled, unlike its menus and bubbles.
    private static func isPageDialog(_ window: NSWindow) -> Bool {
        isChromiumWindow(window) && window.identifier != dockedDevTools && !shouldHide(window)
            && window.styleMask == .borderless && window.level == .normal && !window.title.isEmpty && window.parent == nil
    }

    /// Fixes the dialog to the Ikago window it was placed over, so it stays on the page and moves with the window.
    private static func attachIfDialog(_ window: NSWindow) {
        guard window.isVisible, isPageDialog(window) else { return }
        let center = NSPoint(x: window.frame.midX, y: window.frame.midY)
        guard let host = NSApp.orderedWindows.first(where: {
            !isChromiumWindow($0) && $0.isVisible && $0 !== window && $0.frame.contains(center)
        }) else { return }
        host.addChildWindow(window, ordered: .above)
    }

    /// Closes the Chromium dialogs on `window` while their page is still alive. Chrome's tab does this before a page
    /// goes; without it Chromium closed a Sign in left open after its page was freed, and crashed. One made while Ikago
    /// was in the background isn't shown or attached yet, so it is found by where it was placed. Docked DevTools stays.
    static func closeDialogs(on window: NSWindow) {
        let attached = (window.childWindows ?? []).filter { isChromiumWindow($0) && $0.identifier != dockedDevTools }
        let placed = NSApp.windows.filter { isPageDialog($0) && window.frame.contains(NSPoint(x: $0.frame.midX, y: $0.frame.midY)) }
        for dialog in attached + placed { dialog.close() }
    }

    /// While an Ikago window is full screen, macOS takes every new titled window full screen too, in a Space of its own:
    /// Chromium's hidden ones became an empty black full-screen Space. Chromium's windows opt out on their first update,
    /// which comes before macOS starts the move.
    private static func keepOutOfFullScreen(_ window: NSWindow) {
        guard isChromiumWindow(window), !window.collectionBehavior.contains(.fullScreenNone) else { return }
        window.collectionBehavior.remove([.fullScreenPrimary, .fullScreenAuxiliary])
        window.collectionBehavior.insert(.fullScreenNone)
    }

    private static func hideIfChromium(_ window: NSWindow) {
        guard window.isVisible, shouldHide(window) else { return }
        let wasKey = window.isKeyWindow
        window.alphaValue = 0
        window.orderOut(nil)
        if wasKey { returnKeyboard(from: window) }
    }
}
