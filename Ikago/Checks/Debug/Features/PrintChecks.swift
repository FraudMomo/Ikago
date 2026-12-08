#if DEBUG
import AppKit

/// Print (⌘P) on the engine in front: a print sheet attached to the tab's window, never a panel of its own, and a
/// second ⌘P while it's open doesn't stack another.
@MainActor
enum PrintChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ label: String) {
            print("IKTEST print \(value ? "PASS" : "FAIL") \(label)")
            if !value { failures += 1 }
        }
        defer { print("IKTEST printchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)") }
        func wait(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
            for _ in 0..<Int(seconds * 10) { if condition() { return true }; try? await Task.sleep(for: .milliseconds(100)) }
            return condition()
        }
        let state = browser.state
        guard let tab = state.newTab(url: base + "/page.html"), let window = browser.window else { return check(false, "the fixture opens") }
        defer { state.closeTab(tab.id) }
        _ = await wait(10) { !(browser.activeController?.page?.isLoading ?? true) }
        try? await Task.sleep(for: .milliseconds(500))
        let panels = { NSApp.windows.filter { $0.isVisible && $0 is NSPanel && $0.sheetParent == nil }.count }
        let before = panels()
        browser.printCurrentPage(nil)
        check(await wait(10) { window.attachedSheet != nil }, "Print opens a sheet on the tab's window")
        let sheet = window.attachedSheet
        browser.printCurrentPage(nil)
        try? await Task.sleep(for: .milliseconds(800))
        check(window.attachedSheet === sheet && window.sheets.count == 1, "a second Print doesn't stack another")
        check(panels() == before, "no print panel of its own")
        if let sheet { window.endSheet(sheet, returnCode: .cancel) }
        check(await wait(5) { window.attachedSheet == nil }, "the sheet closes")
    }
}
#endif
