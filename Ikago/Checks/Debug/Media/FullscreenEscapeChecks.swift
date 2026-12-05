#if DEBUG
import AppKit
import Foundation

/// Esc with a page element fullscreen inside a full-screen Ikago window leaves only the element's fullscreen; the window
/// stays full screen. Drives the real transitions (a Space of its own for a few seconds), like `mediafullscreenchecks`.
/// On Chromium the launch needs `IKAGO_TEST_FULLSCREEN=1` (it lifts Chromium's rule that element fullscreen needs a
/// focused page in the key window, which a background run never has).
@MainActor
enum FullscreenEscapeChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ label: String) {
            print("IKTEST fullscreenescape \(value ? "PASS" : "FAIL") \(label)")
            if !value { failures += 1 }
        }
        func wait(_ seconds: Double, _ condition: () async -> Bool) async -> Bool {
            for _ in 0..<Int(seconds * 10) { if await condition() { return true }; try? await Task.sleep(for: .milliseconds(100)) }
            return await condition()
        }
        guard let window = browser.window as? BrowserWindow else { return }
        let file = SessionStore.testDirectory.appending(path: "fullscreen-escape.html")
        let html = """
        <!doctype html><meta charset="utf-8"><title>Fullscreen Escape</title>
        <button id="fullscreen" style="font-size:40px" onclick="document.documentElement.requestFullscreen()">Fullscreen</button>
        """
        do { try html.write(to: file, atomically: true, encoding: .utf8) } catch { return check(false, "write fixture") }
        browser.open(file.absoluteString, inNewTab: true)
        try? await Task.sleep(for: .seconds(1))
        guard let controller = browser.activeController, let page = controller.page else { return check(false, "fixture page starts") }
        func inElementFullscreen() async -> Bool { (try? await page.callAsync("return !!document.fullscreenElement")) as? Bool == true }
        func pressEscape() async {
            if let chromium = page as? CEFWebTab {
                // Chromium's browser sees the key before the page does (`IKCEFClient.OnPreKeyEvent`).
                for type in ["rawKeyDown", "keyUp"] {
                    _ = try? await chromium.devTools("Input.dispatchKeyEvent", ["type": type, "key": "Escape", "code": "Escape",
                                                                               "windowsVirtualKeyCode": 27, "nativeVirtualKeyCode": 53])
                }
            } else {
                // WebKit's element fullscreen has a window of its own, which is the one that gets the key.
                sendEscape(to: NSApp.windows.first { String(describing: type(of: $0)) == "WebCoreFullScreenWindow" } ?? NSApp.keyWindow ?? window)
            }
        }

        // The window is full screen first.
        window.toggleFullScreen(nil)
        check(await wait(6) { window.isInFullScreen }, "the window enters full screen")
        try? await Task.sleep(for: .milliseconds(800))
        // An Esc that reaches the window while an element is fullscreen is the element's, never the window's.
        let original = window.leavesElementFullscreen
        window.leavesElementFullscreen = { true }
        sendEscape(to: window)
        try? await Task.sleep(for: .seconds(1.5))
        check(window.isInFullScreen, "Esc at the window with an element fullscreen leaves the window's full screen alone")
        window.leavesElementFullscreen = original
        check(!browser.leaveElementFullscreen(), "with no element fullscreen, nothing is left")
        try? await FullscreenEscapeChecks.click("fullscreen", page: page, window: window)
        check(await wait(5) { await inElementFullscreen() }, "the page's element goes fullscreen inside it")
        try? await Task.sleep(for: .milliseconds(800))
        print("IKTEST fullscreenescape windows=\(NSApp.windows.map { "\(type(of: $0)) fs=\($0.styleMask.contains(.fullScreen)) key=\($0.isKeyWindow)" })")
        await pressEscape()
        check(await wait(5) { !(await inElementFullscreen()) }, "Esc leaves the element's fullscreen")
        try? await Task.sleep(for: .seconds(1.5))
        check(window.isInFullScreen, "the window stays full screen")

        // Not full screen first: the element's fullscreen takes the window along, and Esc gives both back.
        if window.isInFullScreen { window.toggleFullScreen(nil) }
        check(await wait(6) { !window.isInFullScreen }, "the window leaves full screen")
        try? await Task.sleep(for: .milliseconds(800))
        try? await FullscreenEscapeChecks.click("fullscreen", page: page, window: window)
        check(await wait(5) { await inElementFullscreen() }, "the element goes fullscreen from a window")
        try? await Task.sleep(for: .milliseconds(800))
        await pressEscape()
        check(await wait(5) { !(await inElementFullscreen()) }, "Esc leaves the element's fullscreen again")
        check(await wait(6) { !window.isInFullScreen }, "and the window it took along is back to normal")
        print("IKTEST fullscreenescapechecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }

    private static func sendEscape(to target: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: target.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                            isARepeat: false, keyCode: 53) {
                target.sendEvent(event)
            }
        }
    }

    private static func click(_ id: String, page: WebTab, window: NSWindow) async throws {
        let script = "const r=document.querySelector('#\(id)').getBoundingClientRect();return {x:r.x+r.width/2,y:r.y+r.height/2};"
        guard let rect = try await page.callAsync(script) as? [String: Double], let x = rect["x"], let y = rect["y"] else { throw CocoaError(.coderInvalidValue) }
        let view = page.contentView
        let point = view.convert(NSPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1) {
                if page.engine == .webkit {
                    if type == .leftMouseDown { view.mouseDown(with: event) } else { view.mouseUp(with: event) }
                } else { window.sendEvent(event) }
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}
#endif
