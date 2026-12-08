#if DEBUG
import AppKit

/// The Space swipe (`SpaceSwipe`), driven through its own calls as the gesture makes them: in every layout the window
/// itself stays put while the fingers move, the list follows them with the next Space's list beside it, the pages move
/// the same share of their width with the next page beside them, nothing switches or shows the capsule while they are
/// down, letting go short of a third springs back and past it (or after a flick) switches, the ends of the row give a
/// little and no more, Reduce Motion switches on lift without following, the window becomes the next Space without a
/// visible change, and the motion is continuous. `IKAGO_SHOTS=<folder>` saves the window mid-swipe in each layout.
@MainActor
enum SpaceSwipeChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST spaceswipe \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let state = browser.state, swipe = browser.chrome.spaceSwipe, capsule = browser.chrome.spaceCapsule
        // Waits `ms`, and for a swipe that was let go to come to rest: its spring takes as long as it takes.
        func settle(_ ms: Int) async {
            try? await Task.sleep(for: .milliseconds(ms))
            let start = Date()  // a stuck swipe fails its checks instead of hanging them
            while swipe.isSettling, -start.timeIntervalSinceNow < 3 { try? await Task.sleep(for: .milliseconds(20)) }
        }
        guard let window = browser.window, let stage = window.contentView else {
            print("IKTEST spaceswipechecks FAIL failures=1")
            return
        }
        let original = state.snapshot()
        let preferences = state.browserPreferences, visible = state.sidebarVisible
        let first = state.activeSpaceID
        let middle = state.createSpace(name: "Swipe Middle", symbol: "circle", isolated: false)
        RailHoverShots.seed(5, browser)
        let last = state.createSpace(name: "Swipe Last", symbol: "square", isolated: false)
        RailHoverShots.seed(3, browser)
        if !base.isEmpty, let tab = state.newTab(url: base + "/?swipe") {
            for _ in 0..<80 where !(tab.hasLivePage && !tab.isLoading) { await settle(100) }
        }
        state.switchSpace(middle.id)
        let previous = state.spaces[state.spaces.firstIndex { $0.id == middle.id }! - 1].id
        defer {
            SpaceSwipe.pretendsReducedMotion = false
            state.switchSpace(first)
            state.deleteSpace(last.id)
            state.deleteSpace(middle.id)
            state.browserPreferences = preferences
            state.sidebarVisible = visible
            state.apply(original)
        }

        func difference(_ a: CGImage?, _ b: CGImage?) -> Double {
            guard let a, let b, let x = TransitionChecks.grey(a), let y = TransitionChecks.grey(b), x.count == y.count, !x.isEmpty else { return .infinity }
            var sum = 0
            for index in x.indices { sum += abs(Int(x[index]) - Int(y[index])) }
            return Double(sum) / Double(x.count)
        }
        func pageShift() -> CGFloat { browser.content.pageArea.layer?.sublayerTransform.m41 ?? 0 }
        func untouched() -> Bool {
            stage.subviews.allSatisfy { ($0.layer?.transform).map(CATransform3DIsIdentity) ?? true }
        }
        func back(to id: UUID) async {
            state.switchSpace(id)
            await settle(1400)  // the capsule's hold
        }
        var width = CGFloat(state.sidebarWidth)
        let layouts: [(name: String, apply: () -> Void)] = [
            ("the full sidebar", { LayoutSwitch.set(tabs: false, state: state); state.sidebarMode = .full }),
            ("the icon sidebar", { state.sidebarMode = .icons }),
            ("Top Tabs", { LayoutSwitch.set(tabs: true, state: state); state.sidebarMode = .icons }),
        ]

        for layout in layouts {
            layout.apply()
            // As the gesture measures it: the full sidebar's width, whatever column it starts over.
            width = CGFloat(state.sidebarWidth)
            await back(to: middle.id)
            check(capsule.space == nil && !swipe.isBusy, "\(layout.name): at rest, no capsule and no swipe")
            let views = stage.subviews.count

            // Fingers down, 30% of the way to the next Space.
            check(swipe.begin(width: width), "\(layout.name): a swipe begins")
            swipe.track(share: -0.3)
            await settle(400)
            check(swipe.isTracking && abs(swipe.offset + 0.3 * width) < 1, "\(layout.name): the list follows the fingers (offset \(Int(swipe.offset)) of \(Int(width)))")
            check(state.activeSpaceID == middle.id && capsule.space == nil, "\(layout.name): nothing switched and no capsule while the fingers are down")
            check(untouched() && stage.subviews.count == views, "\(layout.name): the window itself doesn't move and nothing covers it")
            check(swipe.neighbour?.step == 1 && swipe.neighbour?.state.activeSpaceID == last.id,
                  "\(layout.name): the next Space's list is beside this one")
            let travel = browser.content.pageArea.bounds.width + SpacePageSwipe.gap
            check(abs(pageShift() + 0.3 * width / swipe.travel * travel) < 1.5,
                  "\(layout.name): the page moves the same share as the list (\(Int(pageShift())) points)")
            swipe.track(share: 0.2)
            check(swipe.neighbour?.step == -1 && swipe.neighbour?.state.activeSpaceID == previous && pageShift() > 0,
                  "\(layout.name): going back past rest brings in the previous Space instead")
            swipe.track(share: -0.3)
            if let folder = DebugEnvironment.value("IKAGO_SHOTS") {
                RailHoverShots.save(browser, to: folder + "/swipe-" + layout.name.replacingOccurrences(of: " ", with: "-") + ".png")
            }

            // Short of a third: back where it was.
            swipe.end(velocity: 0)
            await settle(700)
            check(state.activeSpaceID == middle.id && !swipe.isBusy && swipe.offset == 0 && swipe.neighbour == nil
                    && abs(pageShift()) < 0.5 && capsule.space == nil,
                  "\(layout.name): letting go short of a third springs back and changes nothing")

            // Past a third: the next Space, the capsule after it.
            swipe.begin(width: width)
            swipe.track(share: -0.5)
            await settle(200)
            check(state.activeSpaceID == middle.id, "\(layout.name): at half way nothing has switched yet")
            swipe.end(velocity: 0)
            await settle(900)
            check(state.activeSpaceID == last.id && !swipe.isBusy && swipe.offset == 0 && untouched(),
                  "\(layout.name): letting go past a third switches to the next Space, and the list is home")
            check(capsule.space?.id == last.id, "\(layout.name): the capsule names it")
            await back(to: middle.id)

            // A flick from a short way.
            swipe.begin(width: width)
            swipe.track(share: 0.1)
            swipe.end(velocity: 900)
            await settle(900)
            check(state.activeSpaceID == previous, "\(layout.name): a flick back from a short way switches to the previous Space")
            await back(to: middle.id)

            // A flick against the drag goes home.
            swipe.begin(width: width)
            swipe.track(share: -0.55)
            swipe.end(velocity: 900)
            await settle(700)
            check(state.activeSpaceID == middle.id && !swipe.isBusy && swipe.offset == 0, "\(layout.name): a flick back against a long drag stays")
        }

        // The ends of the row give a little, and come back.
        layouts[0].apply()
        width = CGFloat(state.sidebarWidth)
        await back(to: last.id)
        swipe.begin(width: width)
        swipe.track(share: -0.8)
        check(swipe.offset < 0 && -swipe.offset <= SpaceSwipe.edgeGive + 0.5, "the last Space gives \(Int(-swipe.offset)) points, at most \(Int(SpaceSwipe.edgeGive))")
        swipe.end(velocity: -300)
        await settle(700)
        check(state.activeSpaceID == last.id && !swipe.isBusy && swipe.offset == 0, "and comes home, in the same Space")
        await back(to: state.spaces[0].id)
        swipe.begin(width: width)
        swipe.track(share: 0.8)
        check(swipe.offset > 0 && swipe.offset <= SpaceSwipe.edgeGive + 0.5, "the first Space gives a little too (\(Int(swipe.offset)) points)")
        swipe.end(velocity: 300)
        await settle(700)
        check(state.activeSpaceID == state.spaces[0].id && !swipe.isBusy, "and comes home, in the same Space")

        // Reduce Motion: nothing follows the fingers; the Space changes on lift.
        await back(to: middle.id)
        SpaceSwipe.pretendsReducedMotion = true
        swipe.begin(width: width)
        swipe.track(share: -0.6)
        check(swipe.offset == 0 && state.activeSpaceID == middle.id, "Reduce Motion: the list stays put while the fingers move")
        swipe.end(distance: -0.6 * width, velocity: 0)
        await settle(500)
        check(state.activeSpaceID == last.id && !swipe.isBusy, "Reduce Motion: lifting past a third switches")
        await back(to: middle.id)
        swipe.begin(width: width)
        swipe.end(distance: -0.2 * width, velocity: 0)
        await settle(300)
        check(state.activeSpaceID == middle.id && !swipe.isBusy, "Reduce Motion: lifting short of a third stays")
        SpaceSwipe.pretendsReducedMotion = false

        // Continuity: the list under the fingers, the switch after them, and a swipe that returns leaves the window as it was.
        await back(to: middle.id)
        func fingersMove(to share: CGFloat) async -> [Double] {
            async let steps = TransitionChecks.record(window, rect: .null, seconds: 2.4, name: "swipe")
            await settle(80)
            swipe.begin(width: width)
            for step in 1...30 {
                swipe.track(share: share * CGFloat(step) / 30)
                await settle(12)
            }
            return await steps
        }
        let rest = RailHoverShots.stack(window)
        TransitionChecks.report(await fingersMove(to: -0.3), "the list and page follow the fingers without a jump", check)
        swipe.end(velocity: 0)
        while swipe.isBusy { await settle(50) }
        await settle(300)
        check(difference(rest, RailHoverShots.stack(window)) < 0.5, "a swipe that returns leaves the window as it was")
        async let switching = TransitionChecks.record(window, rect: .null, seconds: 1.6, name: "swipe-switch")
        await settle(80)
        swipe.begin(width: width)
        swipe.track(share: -0.4)
        swipe.end(velocity: -400)
        TransitionChecks.report(await switching, "the switch carries on from the fingers without a jump", check)
        check(state.activeSpaceID == last.id, "and lands in the next Space")

        // The hand-over: the window just before it becomes the next Space, and just after, look the same.
        await back(to: middle.id)
        var landed: CGImage?
        SpaceSwipe.onLanding = { landed = RailHoverShots.stack(window) }
        swipe.begin(width: width)
        swipe.track(share: -0.6)
        await settle(500)
        swipe.end(velocity: -200)
        while swipe.isBusy { await settle(20) }
        await settle(250)
        SpaceSwipe.onLanding = nil
        let after = RailHoverShots.stack(window)
        if let folder = DebugEnvironment.value("IKAGO_SHOTS") {
            for (name, image) in [("landing", landed), ("landed", after)] {
                if let image { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/swipe-\(name).png")) }
            }
        }
        let drift = difference(landed, after)
        check(drift < 2.5, "the window becomes the next Space without a visible change (a mean of \(String(format: "%.2f", drift)) of 255)")

        // The sidebar changing while a swipe carries on (another layout, a hover mode) never leaves it half done, and the
        // next swipe still works, in either direction of the change.
        LayoutSwitch.set(tabs: false, state: state)
        state.sidebarMode = .full
        for mode in [SidebarMode.icons, .full] {
            await back(to: middle.id)
            let pageViews = browser.content.pageArea.subviews.count
            swipe.begin(width: width)
            swipe.track(share: -0.6)
            swipe.end(velocity: -200)
            state.sidebarMode = mode
            await settle(Int(SpaceSwipe.longest * 1000) + 300)
            check(!swipe.isBusy && state.activeSpaceID == last.id && pageShift() == 0
                  && browser.content.pageArea.subviews.count == pageViews && swipe.neighbour == nil,
                  "changing the sidebar to \(mode) while a swipe carries on still lands it, and leaves the page as it was")
            swipe.begin(width: width)
            swipe.track(share: 0.6)
            swipe.end(velocity: 200)
            await settle(Int(SpaceSwipe.longest * 1000) + 300)
            check(state.activeSpaceID == middle.id && !swipe.isBusy, "and the next swipe works")
        }
        // The gesture as a trackpad sends it (scroll events with phases, made inside the app: the pointer never moves),
        // in the icon sidebar with Magnify open under the pointer. Magnify's own window takes the pointer, so the events
        // go to it, and it closes as the swipe starts: the swipe still follows the fingers to the next Space.
        state.browserPreferences.railHoverEffect = .magnify
        state.sidebarMode = .icons
        await back(to: middle.id)
        let model = browser.chrome.rail
        func fingers(_ total: CGFloat, down: CGFloat = 0, over point: NSPoint, steps: Int = 12) async {
            for index in 0...(steps + 1) {
                // Whichever window is under the pointer now, as the window server would choose.
                let target = window.childWindows?.first { $0.isVisible && !$0.ignoresMouseEvents && $0.frame.contains(window.convertPoint(toScreen: point)) } ?? window
                let phase: Int64 = index == 0 ? 1 : index == steps + 1 ? 4 : 2
                let dx = index == 0 || index == steps + 1 ? 0 : total / CGFloat(steps)
                let dy = index == 0 || index == steps + 1 ? 0 : down / CGFloat(steps)
                guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0) else { return }
                let screen = window.convertPoint(toScreen: point)
                cg.location = CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screen.y)
                // Stamped now, as the window server would: the swipe paces the list by the events' times.
                cg.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
                cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(dx))
                cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
                cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(dy))
                cg.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(target.windowNumber))
                cg.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(target.windowNumber))
                if let event = NSEvent(cgEvent: cg) {
                    if index == 0 { print("IKTEST spaceswipe gesture to \(target === window ? "the window" : "Magnify's window")") }
                    swipe.gesture.handleForCheck(event, in: target)
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        await settle(600)
        if let surface = model.surface, let rect = surface.windowRect, let tile = model.growableTilesForCheck.first {
            let point = NSPoint(x: rect.midX, y: tile.tile.midY)
            model.pretendPointer = .some(point)
            model.startForCheck(rail: surface, effect: .magnify)
            await settle(700)
            check(model.shown && browser.railOverlay?.takesPointer == true, "Magnify is open, its window taking the pointer")
            // A scroll down the tab list that drifts sideways stays a scroll: the gesture is decided on its first points.
            await fingers(-70, down: -160, over: point)
            await settle(200)
            check(state.activeSpaceID == middle.id && !swipe.isBusy && swipe.neighbour == nil, "a scroll down the list that drifts sideways never swipes")
            await settle(700)
            let during = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(120))
                return !model.shown && swipe.isBusy
            }
            await fingers(-CGFloat(state.sidebarWidth) * 0.6, over: point)
            check(await during.value, "Magnify steps aside while the swipe moves the tiles")
            await settle(Int(SpaceSwipe.longest * 1000) + 300)
            check(state.activeSpaceID == last.id && !swipe.isBusy, "a two-finger swipe over Magnify switches to the next Space")
            await settle(400)
            check(model.shown, "and Magnify comes back under the still pointer")
            // A hard flick: the system speeds its scroll amounts up, far past the whole way in a few events. The list
            // follows no faster than its top speed, so on lift it is short of the way and lands the rest.
            await fingers(CGFloat(state.sidebarWidth) * 1.5, over: point, steps: 3)
            let followed = swipe.gesture.followedForCheck
            check(abs(followed) < CGFloat(state.sidebarWidth) * 0.6 && swipe.isSettling && state.activeSpaceID == last.id,
                  "a hard flick follows at the top speed and lands the rest (\(Int(followed)) of \(Int(CGFloat(state.sidebarWidth) * 1.5)) points followed)")
            await settle(Int(SpaceSwipe.longest * 1000) + 300)
            check(state.activeSpaceID == middle.id && !swipe.isBusy, "and lands on the previous Space")
            await settle(400)
            // Closing a tab under Magnify: its tile animates out, and Magnify passes over it at once to the tiles left.
            if let closing = model.growableTilesForCheck.compactMap({ item -> String? in
                if case .tab(let id) = item.kind, state.tab(id)?.pinned == false { return id } else { return nil }
            }).first {
                browser.closeTab(closing)
                check(!model.growableTilesForCheck.contains { $0.kind == .tab(closing) }, "Magnify passes over a closed tab's tile as it goes")
            }
            // Over the rail's empty places (by the lights, below the last tile), Magnify lets go, as off the rail.
            model.pretendPointer = .some(NSPoint(x: rect.midX, y: rect.minY + 20))
            await settle(900)
            check(!model.shown, "Magnify lets go below the last tile, still on the rail")
            model.pretendPointer = nil
        } else {
            check(false, "Magnify follows the icon sidebar")
        }
        state.browserPreferences.railHoverEffect = preferences.railHoverEffect
        print("IKTEST spaceswipechecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
