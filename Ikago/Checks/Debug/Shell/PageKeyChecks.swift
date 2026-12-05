#if DEBUG
import AppKit

/// A key a page didn't mark handled comes back from the engine and climbs the responder chain to the window, where
/// AppKit beeps (YouTube seeking on ← and → beeped). The re-sent key goes to the key window, which a check's window in the
/// background isn't, so this checks the window's end of the chain itself: with the page holding the keyboard, a key that
/// reaches it ends silently; with anything else holding it, macOS's beep stays.
@MainActor
enum PageKeyChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST pagekey \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        // A page of its own: whatever the runs before left in front may be one of Ikago's pages.
        let state = browser.state
        browser.open("about:blank#page-keys", inNewTab: true)
        let tab = state.activeTabID
        defer { if let tab { state.closeTab(tab) } }
        for _ in 0..<150 where browser.activeController?.page == nil { try? await Task.sleep(for: .milliseconds(20)) }
        guard let window = browser.window as? BrowserWindow, let controller = browser.activeController, controller.page != nil else {
            check(false, "a page is open")
            return print("IKTEST pagekeychecks FAIL failures=\(failures)")
        }
        let before = window.firstResponder
        defer { _ = window.makeFirstResponder(before) }
        // As the app gives the page the keyboard (a tab switch, a click).
        controller.focus()
        try? await Task.sleep(for: .milliseconds(200))
        check(window.pageHasKeyboard, "the page has the keyboard (\(window.firstResponder.map { "\(type(of: $0))" } ?? "nil"))")
        let silenced = BrowserWindow.silenced, unanswered = BrowserWindow.unanswered.count
        window.noResponder(for: #selector(NSResponder.keyDown(with:)))
        check(BrowserWindow.silenced == silenced + 1 && BrowserWindow.unanswered.count == unanswered,
              "a page key nothing took ends without a beep")
        // Anything else keeps macOS's beep (not sounded here: the decision is what's checked).
        _ = window.makeFirstResponder(nil)
        check(!window.pageHasKeyboard, "with the keyboard away from the page, an unanswered key still beeps")
        print("IKTEST pagekeychecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
