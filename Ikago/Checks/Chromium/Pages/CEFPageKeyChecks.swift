import AppKit

/// Keys a Chromium page takes never reach the end of the window's responder chain, and one it hands back unhandled ends
/// there without AppKit's beep: arrows a page handles (a video seeking) beeped while they worked.
@MainActor
enum CEFPageKeyChecks {
    static func run(_ shell: BrowserWindowController, page: CEFWebTab) async throws {
        guard let window = shell.window as? BrowserWindow else { throw CEFError.noResult }
        // Chromium takes keys only in the key window.
        func render(_ view: NSView) -> NSView? {
            if NSStringFromClass(type(of: view)).contains("RenderWidgetHostView") { return view }
            return view.subviews.lazy.compactMap(render).first
        }
        guard let view = render(page.contentView) else { throw CEFError.script("No Chromium render view to type into.") }
        NSApp.activate(); window.makeKeyAndOrderFront(nil)
        _ = window.makeFirstResponder(view)
        try await Task.sleep(for: .milliseconds(300))
        print("CEF_PAGE_KEYS responder=\(window.firstResponder.map { "\(type(of: $0))" } ?? "nil") key=\(window.isKeyWindow)")
        for mode in ["prevent", "listen"] {
            _ = try await page.evaluate("""
                window.__keys = 0;
                if (!window.__keyListener) { window.__keyListener = true;
                  document.addEventListener('keydown', e => { window.__keys++; if (window.__prevent) e.preventDefault(); }, true); }
                window.__prevent = \(mode == "prevent"); true
                """)
            BrowserWindow.unanswered = []
            let arrows: [(UInt16, Int)] = [(123, NSLeftArrowFunctionKey), (124, NSRightArrowFunctionKey),
                                           (125, NSDownArrowFunctionKey), (126, NSUpArrowFunctionKey)]
            for (code, scalar) in arrows {
                let text = String(Character(UnicodeScalar(scalar)!))
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [.numericPad, .function],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                        characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) else { throw CEFError.noResult }
                    window.sendEvent(event)
                }
                try await Task.sleep(for: .milliseconds(200))
            }
            try await Task.sleep(for: .milliseconds(600))
            let keys = (try await page.evaluate("window.__keys") as? NSNumber)?.intValue ?? -1
            print("CEF_PAGE_KEYS \(mode) page=\(keys) unanswered=\(BrowserWindow.unanswered)")
            guard keys == 4 else { throw CEFError.script("The Chromium page got \(keys) of 4 arrow presses (\(mode)).") }
            guard BrowserWindow.unanswered.isEmpty else {
                throw CEFError.script("Arrows the Chromium page took reached the end of the responder chain and beeped (\(mode)): \(BrowserWindow.unanswered).")
            }
        }
        // A key Chromium hands back unhandled ends at the window without a beep.
        let silenced = BrowserWindow.silenced
        guard window.pageHasKeyboard else { throw CEFError.script("The window doesn't see the Chromium page holding the keyboard.") }
        window.noResponder(for: #selector(NSResponder.keyDown(with:)))
        guard BrowserWindow.silenced == silenced + 1 else { throw CEFError.script("An unhandled Chromium page key still beeped.") }
        // Typing into the page keeps its tab awake (`TypedInput`); a script setting a value doesn't count.
        _ = try await page.evaluate("const f = document.createElement('textarea'); document.body.append(f); f.value = 'set'; f.dispatchEvent(new Event('input', {bubbles: true})); f.focus(); true")
        try await Task.sleep(for: .milliseconds(300))
        guard !page.hasTypedInput else { throw CEFError.script("A page's own input event counted as the person typing.") }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "a", charactersIgnoringModifiers: "a",
                isARepeat: false, keyCode: 0) else { throw CEFError.noResult }
            window.sendEvent(event)
        }
        for _ in 0..<40 where !page.hasTypedInput { try await Task.sleep(for: .milliseconds(50)) }
        guard page.hasTypedInput else { throw CEFError.script("Typing into the Chromium page wasn't heard.") }
        print("CEF_PAGE_KEYS_OK arrows-handled-without-beep unhandled-silent typing-heard")
    }
}
