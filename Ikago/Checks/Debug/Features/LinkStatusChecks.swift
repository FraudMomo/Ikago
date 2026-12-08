#if DEBUG
import AppKit

/// The hovered link's pill (`LinkStatusView`): it waits a moment before showing, starts at a third of the page, keeps a
/// long address's site whole, goes to the other corner when the pointer comes near, sinks out of the way where both
/// corners are in the pointer's way, widens to the whole address when kept on one link, and goes after the link is left.
@MainActor
enum LinkStatusChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST linkstatus \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        guard let content = browser.window?.contentView else {
            print("IKTEST linkstatuschecks FAIL failures=1")
            return
        }
        let delays = (LinkStatusView.showDelay, LinkStatusView.hideDelay, LinkStatusView.expandDelay)
        LinkStatusView.expandDelay = 0.6
        defer { (LinkStatusView.showDelay, LinkStatusView.hideDelay, LinkStatusView.expandDelay) = delays }
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .milliseconds(Int(seconds * 1000))) }

        // Elision on its own.
        let address = "https://www.example.com/articles/2026/12/a-very-long-path-with-many-words-in-it?query=value&more=1"
        check(LinkStatusView.elided("https://example.com/", to: 400) == "https://example.com/", "a short address is shown whole")
        let short = LinkStatusView.elided(address, to: 220)
        check(short.hasPrefix("https://www.example.com…") && short.hasSuffix("more=1") && LinkStatusView.width(of: short) <= 220,
              "a long address keeps its site whole and its end, and fits")
        let narrow = LinkStatusView.elided(address, to: 90)
        check(narrow.contains("…") && LinkStatusView.width(of: narrow) <= 90, "where the site doesn't fit, both ends show")

        let host = NSView(frame: NSRect(x: 0, y: 0, width: 1500, height: 500))
        content.addSubview(host)
        defer { host.removeFromSuperview() }
        let pill = LinkStatusView()
        host.addSubview(pill)
        var pointer: NSPoint? = NSPoint(x: 450, y: 300)
        pill.pointer = { _ in pointer }

        pill.show(address, in: host)
        check(!pill.isShowing, "it waits a moment before showing")
        await pause(LinkStatusView.showDelay + 0.3)
        check(pill.isShowing && pill.corner == .leading && pill.frame.minX < 20, "it shows at the bottom-left corner")
        check(pill.frame.width <= 500 + 0.5, "on a wide page it starts at a third of the page's width")

        pointer = NSPoint(x: 40, y: 20)
        pill.place(animated: false)
        check(pill.corner == .trailing && pill.frame.maxX > 1480 && !pill.frame.contains(pointer!),
              "the pointer near it moves it to the other corner")
        pointer = NSPoint(x: 450, y: 300)
        pill.place(animated: false)
        check(pill.corner == .leading, "it comes back when the pointer leaves")

        let before = pill.frame.width
        await pause(LinkStatusView.expandDelay + 0.4)
        check(pill.frame.width > before + 20 && pill.label(fits: address), "kept on one link, it widens to the whole address")

        host.setFrameSize(NSSize(width: 700, height: 500))
        pill.show(address + "&other=1", in: host)
        pill.place(animated: false)
        check(pill.frame.width > 400, "on a narrow page (a split pane) it starts wider, up to 480 points")

        host.setFrameSize(NSSize(width: 340, height: 500))
        pointer = NSPoint(x: 170, y: 18)
        pill.place(animated: false)
        check(pill.sunk > 0 && !pill.frame.contains(pointer!), "where both corners are in the way, it sinks below the pointer")

        pointer = NSPoint(x: 170, y: 300)
        pill.show(nil, in: host)
        check(pill.isShowing, "leaving a link, it stays a moment")
        await pause(LinkStatusView.hideDelay + 0.5)
        check(!pill.isShowing, "then it goes")
        print("IKTEST linkstatuschecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
