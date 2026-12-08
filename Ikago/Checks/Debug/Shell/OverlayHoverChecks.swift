#if DEBUG
import AppKit
import SwiftUI

/// Design standard: whatever is on top takes the pointer. A card, a sheet or Peek over the page leaves the page no hover
/// and no cursor underneath. AppKit sends pointer moves to every tracking area under the pointer whatever covers it, so the
/// page's host steps its tracking region out from under the pointer (`ContentContainerView.pointerMoved`). For each kind
/// of overlay, a grid of pointer positions over the page checks that the page is tracked exactly where a click would reach
/// it, that clicks still reach it wherever it is exposed, and that the page itself never moves.
@MainActor
enum OverlayHoverChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST overlayhover \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        guard let window = browser.window, let root = window.contentView, let frameView = root.superview,
              let host = root.firstDescendant(of: ContentContainerView.self),
              let content = host.subviews.first?.subviews.first else {
            check(false, "the page's host is in the window")
            return print("IKTEST overlayhoverchecks FAIL failures=\(failures)")
        }
        let prompt = AppUpdates.shared.prompt, background = UpdatePrompt.presentsInBackground
        defer {
            prompt.phase = nil
            UpdatePrompt.presentsInBackground = background
            CrashReports.shared.showForCheck(false)
            WhatsNew.shared.showSample(nil)
            browser.chrome.showWhatsNew = false
            host.pointerMoved(to: nil)
        }
        let overlays: [(name: String, show: () -> Void, hide: () -> Void)] = [
            ("nothing", {}, {}),
            ("the update card", {
                UpdatePrompt.presentsInBackground = true
                withAnimation(.ikago) { prompt.phase = .checking }
            }, { prompt.phase = nil }),
            ("the crash report card", { CrashReports.shared.showForCheck(true) }, { CrashReports.shared.showForCheck(false) }),
            ("the What's New sheet", {
                WhatsNew.shared.showSample(WhatsNew.Notes(version: "0.9.1", security: false, chromium: nil, notes: ["**Checks:** a sample note."]))
                browser.chrome.showWhatsNew = true
            }, {
                browser.chrome.showWhatsNew = false
                WhatsNew.shared.showSample(nil)
            }),
            ("the quick note", { browser.showQuickNote(nil) }, { browser.closeQuickNote() }),
            ("a note stuck on the site", { browser.stickNoteOnSite(nil) }, {
                let store = NotesStore.store(for: browser.state)
                for note in browser.state.activeTab.map({ store.stickies(on: $0.url) }) ?? [] { store.remove(note.id) }
            }),
        ]
        for overlay in overlays {
            overlay.show()
            try? await Task.sleep(for: .milliseconds(700))
            let placed = content.convert(content.bounds, to: nil)
            let area = host.convert(host.bounds, to: nil).insetBy(dx: 2, dy: 2)
            var covered = 0, mismatched: [NSPoint] = [], clicks: [NSPoint] = [], moved = false
            for x in stride(from: area.minX, to: area.maxX, by: 24) {
                for y in stride(from: area.minY, to: area.maxY, by: 24) {
                    let point = NSPoint(x: x, y: y)
                    func onPage() -> Bool { root.hitTest(frameView.convert(point, from: nil))?.isDescendant(of: content) == true }
                    let before = onPage()
                    host.pointerMoved(to: point)
                    let tracked = host.trackedRect.contains(point)
                    if !before { covered += 1 }
                    if tracked != before { mismatched.append(point) }
                    if onPage() != before { clicks.append(point) }
                    if content.convert(content.bounds, to: nil) != placed { moved = true }
                }
            }
            func list(_ points: [NSPoint]) -> String { points.prefix(4).map { "(\(Int($0.x)),\(Int($0.y)))" }.joined(separator: " ") }
            check(mismatched.isEmpty, "with \(overlay.name), the page is tracked only where it is on top\(mismatched.isEmpty ? "" : ": \(mismatched.count) points, " + list(mismatched))")
            check(clicks.isEmpty, "with \(overlay.name), clicks reach the page wherever it is exposed\(clicks.isEmpty ? "" : ": " + list(clicks))")
            check(!moved, "with \(overlay.name), the page stays where it is")
            if overlay.name != "nothing" { check(covered > 0, "\(overlay.name) covers part of the page (\(covered) points)") }
            host.pointerMoved(to: nil)
            check(host.trackedRect == host.convert(host.bounds, to: nil),
                  "with \(overlay.name), the pointer gone, the whole page is tracked again")
            overlay.hide()
            try? await Task.sleep(for: .milliseconds(400))
        }
        print("IKTEST overlayhoverchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
