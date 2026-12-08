#if DEBUG
import AppKit

/// The Space name capsule (`SpaceCapsule`): none at launch, one per switch with the Space's name, centred on the page and
/// inside it in every layout, gone after its hold, replaced (not restarted from nothing) by a quick second switch, and
/// never taking a click from the page. Run first in a launch, so it sees the window as it opens.
@MainActor
enum SpaceCapsuleChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST spacecapsule \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        func settle(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        let state = browser.state, capsule = browser.chrome.spaceCapsule

        check(capsule.space == nil && !LayoutChecks.isPresent("space-capsule"), "no capsule at launch")

        let original = state.snapshot()
        let home = state.activeSpaceID
        let work = state.createSpace(name: "Capsule Work", symbol: "briefcase.fill", isolated: false)
        let play = state.createSpace(name: "Capsule Play 🎮", symbol: "🎮", isolated: false)
        await settle(400)
        check(capsule.space?.name == "Capsule Play 🎮" && LayoutChecks.isPresent("space-capsule"), "creating a Space shows its name (\(capsule.space?.name ?? "nil"))")

        // Every layout: centred on the page, inside it, and the page gets a click at its middle.
        let layouts: [(name: String, apply: () -> Void)] = [
            ("the full sidebar", { LayoutSwitch.set(tabs: false, state: state); state.sidebarMode = .full }),
            ("the icon sidebar", { state.sidebarMode = .icons }),
            ("Top Tabs", { LayoutSwitch.set(tabs: true, state: state); state.sidebarMode = .icons }),
            ("a hidden sidebar", { state.sidebarMode = .hidden }),
        ]
        for layout in layouts {
            await settle(1500)
            layout.apply()
            await settle(600)
            state.switchSpace(work.id)
            await settle(400)
            check(capsule.space?.name == "Capsule Work", "\(layout.name): switching shows \"Capsule Work\" (\(capsule.space?.name ?? "nil"))")
            geometry(layout.name, browser, check)
            state.selectAdjacentSpace(1)  // the shortcut's way
            await settle(300)
            check(capsule.space?.name == "Capsule Play 🎮", "\(layout.name): Next Space shows \"Capsule Play 🎮\" (\(capsule.space?.name ?? "nil"))")
        }

        // The hold ends: gone after about two seconds.
        await settle(2000)
        check(capsule.space == nil && !LayoutChecks.isPresent("space-capsule"), "the capsule is gone after its hold")

        // A second switch within the hold replaces the name and restarts it: still up when the first one's hold would
        // have ended, gone after the second's.
        state.switchSpace(home)
        await settle(600)
        state.switchSpace(work.id)
        await settle(700)
        check(capsule.space?.name == "Capsule Work" && LayoutChecks.isPresent("space-capsule"), "a second switch keeps one capsule, with the last Space's name (\(capsule.space?.name ?? "nil"))")
        await settle(1800)
        check(capsule.space == nil, "and it goes after the second switch's own hold")

        // Several in a blink: the last one shows.
        state.switchSpace(play.id)
        await settle(50)
        state.switchSpace(home)
        await settle(50)
        state.switchSpace(work.id)
        await settle(300)
        check(capsule.space?.name == "Capsule Work", "three quick switches show the last Space (\(capsule.space?.name ?? "nil"))")
        await settle(1800)

        state.switchSpace(home)
        state.deleteSpace(play.id)
        state.deleteSpace(work.id)
        state.apply(original)
        await settle(1800)
        print("IKTEST spacecapsulechecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }

    private static func geometry(_ layout: String, _ browser: BrowserWindowController, _ check: (Bool, String) -> Void) {
        guard let capsule = LayoutChecks.frames["space-capsule"], let page = LayoutChecks.frames["content"],
              let view = browser.window?.contentView else {
            return check(false, "\(layout): the capsule and the page have frames")
        }
        check(page.contains(capsule) && capsule.minY - page.minY < 60, "\(layout): the capsule is inside the page, near its top (\(capsule) in \(page))")
        check(abs(capsule.midX - page.midX) < 1, "\(layout): the capsule is centred on the page (\(capsule.midX) against \(page.midX))")
        let hit = view.hitTest(NSPoint(x: capsule.midX, y: view.bounds.height - capsule.midY))
        var owner = hit
        while let current = owner, current !== browser.content.view { owner = current.superview }
        check(owner != nil, "\(layout): a click at its middle reaches the page (\(hit.map { String(describing: type(of: $0)) } ?? "nil"))")
    }
}
#endif
