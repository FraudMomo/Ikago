#if DEBUG
import AppKit
import SwiftUI

/// Design standard: motion is continuous. Nothing swaps for something else in one frame at the start or end of a
/// transition (a pop): the icon sidebar's hover effects are recorded from Ikago's own windows while they open and close,
/// and each frame's change is compared. A pop is one frame that carries most of the change, or that stands far above
/// the frames either side of it (the Show Names pop: half the change in one frame, none either side). An eased curve
/// is uneven but smooth, its largest step a little over the next.
@MainActor
enum TransitionChecks {
    /// The most of a transition's change one frame may carry, and how far above both its neighbours it may stand.
    static let largestShare = 0.5
    static let aboveNeighbours = 4.0

    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST transition \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let state = browser.state, model = browser.chrome.rail
        let preferences = state.browserPreferences, visible = state.sidebarVisible
        let home = state.activeSpaceID
        let space = state.createSpace(name: "Transition Checks", symbol: "circle", isolated: false)
        state.switchSpace(space.id)
        defer {
            model.pretendPointer = nil
            state.browserPreferences = preferences
            state.sidebarVisible = visible
            state.switchSpace(home)
            state.deleteSpace(space.id)
        }
        LayoutSwitch.set(tabs: false, state: state)
        state.browserPreferences.sidebarCompact = true
        state.sidebarVisible = true
        RailHoverShots.seed(6, browser)
        if let tab = state.tabs.first(where: { $0.spaceID == space.id }) { state.togglePin(tab.id) }
        let group = state.createFolder(named: "Group")
        if let tab = state.tabs.last(where: { $0.spaceID == space.id && !$0.pinned }) { state.moveToFolder(tab.id, folderID: group.id) }

        for effect in [RailHoverEffect.widen, .expand, .magnify] {
            state.browserPreferences.railHoverEffect = effect
            try? await Task.sleep(for: .milliseconds(900))
            guard let window = browser.window, let surface = model.surface, let rail = surface.windowRect,
                  let screen = NSScreen.screens.first else {
                check(false, "\(effect): the rail is on screen to record")
                continue
            }
            // The rail's column, in screen coordinates from the top, where the effects hand back to the rail's own tiles.
            let column = CGRect(x: window.frame.minX + rail.minX, y: screen.frame.maxY - (window.frame.minY + rail.maxY),
                                width: rail.width, height: rail.height)
            model.pretendPointer = .some(NSPoint(x: rail.midX, y: rail.maxY - 160))
            model.startForCheck(rail: surface, effect: effect)
            let opening = await record(window, rect: column, seconds: 0.7, name: "\(effect)-open")
            report(opening, "\(effect) opens without a pop", check)
            model.pretendPointer = .some(nil)
            let closing = await record(window, rect: column, seconds: 0.8, name: "\(effect)-close")
            report(closing, "\(effect) closes onto the rail without a pop", check)
            try? await Task.sleep(for: .milliseconds(300))
        }
        await pageMovesWithSpace(browser, from: space.id, check)
        await splitEntryStaysPut(browser, from: space.id, check)
        var restore = Transaction()
        restore.disablesAnimations = true
        withTransaction(restore) {
            model.pretendPointer = nil
            LayoutSwitch.set(tabs: preferences.sidebarTopTabs == true, state: state)
            state.browserPreferences = preferences
            state.sidebarVisible = visible
            state.switchSpace(home)
        }
        try? await Task.sleep(for: .milliseconds(400))
        print("IKTEST transitionchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }

    private static func splitEntryStaysPut(_ browser: BrowserWindowController, from home: UUID, _ check: (Bool, String) -> Void) async {
        let state = browser.state
        guard browser.window != nil else { return }
        for (label, tabs, addressAbove, rail) in [
            ("sidebar-full-in-sidebar", false, false, false),
            ("sidebar-rail-in-sidebar", false, false, true),
            ("sidebar-full-above", false, true, false),
            ("sidebar-rail-above", false, true, true),
            ("top-tabs-rail", true, false, true),
        ] {
            var setup = Transaction()
            setup.disablesAnimations = true
            withTransaction(setup) {
                LayoutSwitch.set(tabs: tabs, state: state)
                state.browserPreferences.addressAbovePage = addressAbove ? true : nil
                state.browserPreferences.sidebarCompact = rail ? true : nil
                state.sidebarVisible = true
            }
            let normal = state.newTab(url: "ikago://history")!
            let s1 = state.newTab(url: "ikago://bookmarks", select: false)!
            let s2 = state.newTab(url: "ikago://downloads", select: false)!
            state.select(s1.id)
            state.splitActive(with: s2.id)
            state.select(normal.id)
            try? await Task.sleep(for: .milliseconds(500))
            let beforeArea = browser.content.pageArea.convert(browser.content.pageArea.bounds, to: nil)
            // Select the split pair with the same animation a sidebar/rail click uses.
            withAnimation(.ikago) { state.select(s1.id) }
            var areaOrigins: [CGFloat] = []
            var hostHeights: [CGFloat] = []
            var pageTops: [CGFloat] = []
            for _ in 0..<25 {
                try? await Task.sleep(for: .milliseconds(16))
                let area = browser.content.pageArea.convert(browser.content.pageArea.bounds, to: nil)
                areaOrigins.append(area.minY)
                if let host = browser.content.controller(for: s1.id)?.hostView {
                    hostHeights.append(host.bounds.height)
                    let pageInWindow = host.convert(host.pageFrame, to: nil)
                    pageTops.append(pageInWindow.maxY)
                }
            }
            let minY = areaOrigins.min() ?? beforeArea.minY
            let maxY = areaOrigins.max() ?? beforeArea.minY
            let hostMin = hostHeights.min() ?? 0
            let hostMax = hostHeights.max() ?? 0
            let pageTopMin = pageTops.min() ?? 0
            let pageTopMax = pageTops.max() ?? 0
            let drift = max(maxY - minY, pageTopMax - pageTopMin)
            check(drift < 1.0 && abs(hostMax - hostMin) < 1.0, "entering split view in \(label) does not slide the page (drift=\(String(format: "%.1f", drift)))")
            state.unsplitGroup(containing: s1.id)
            // Also check creating a brand-new split from a normal tab with an active animation.
            state.select(normal.id)
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(.ikago) { state.splitActive(with: s2.id) }
            var createOrigins: [CGFloat] = []
            for _ in 0..<25 {
                try? await Task.sleep(for: .milliseconds(16))
                createOrigins.append(browser.content.pageArea.convert(browser.content.pageArea.bounds, to: nil).minY)
            }
            let createDrift = (createOrigins.max() ?? 0) - (createOrigins.min() ?? 0)
            check(createDrift < 1.0, "creating split view in \(label) does not slide the page (drift=\(String(format: "%.1f", createDrift)))")
            state.unsplitGroup(containing: s1.id)
            state.unsplitGroup(containing: normal.id)
            state.closeTab(s1.id, removingPin: true)
            state.closeTab(s2.id, removingPin: true)
            state.closeTab(normal.id, removingPin: true)
        }
    }

    /// Moving to the next Space and back, the page slides between the two Spaces' pages (`SpacePageTransition`): two
    /// pages that look nothing alike, so a swap in one frame would be the whole change.
    private static func pageMovesWithSpace(_ browser: BrowserWindowController, from home: UUID, _ check: (Bool, String) -> Void) async {
        let state = browser.state
        state.switchSpace(home)
        state.newTab(url: "ikago://history")
        let other = state.createSpace(name: "Transition Pages", symbol: "square", isolated: false)
        state.switchSpace(other.id)
        state.newTab(url: "ikago://settings")
        defer { state.switchSpace(home); state.deleteSpace(other.id) }
        state.switchSpace(home)
        try? await Task.sleep(for: .milliseconds(900))
        let page = browser.content.pageArea
        guard let window = browser.window, page.window === window, let screen = NSScreen.screens.first else {
            return check(false, "the page is on screen to record")
        }
        let frame = page.convert(page.bounds, to: nil)
        let rect = CGRect(x: window.frame.minX + frame.minX, y: screen.frame.maxY - (window.frame.minY + frame.maxY),
                          width: frame.width, height: frame.height)
        for (target, name) in [(other.id, "next"), (home, "previous")] {
            async let steps = record(window, rect: rect, seconds: 0.6, name: "space-\(name)")
            try? await Task.sleep(for: .milliseconds(40))
            state.switchSpace(target)
            report(await steps, "the page moves to the \(name) Space without a pop", check)
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    /// Each frame's mean change from the one before (0–255 grey). With `IKAGO_TRANSITION_FRAMES` set to a folder, the
    /// frames are saved there as <name>-<n>.png, to see what a failing transition does.
    static func record(_ window: NSWindow, rect: CGRect, seconds: Double, name: String) async -> [Double] {
        var frames: [[UInt8]] = [], times: [Double] = []
        let folder = ProcessInfo.processInfo.environment["IKAGO_TRANSITION_FRAMES"]
        let start = CACurrentMediaTime()
        while CACurrentMediaTime() - start < seconds {
            try? await Task.sleep(for: .milliseconds(4))
            guard let image = RailHoverShots.stack(window, rect: rect) else { continue }
            if let folder {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: "\(folder)/\(name)-\(frames.count).png"))
            }
            if let grey = grey(image) { frames.append(grey); times.append(CACurrentMediaTime() - start) }
        }
        if folder != nil { print("IKTEST transition times \(name): " + times.map { String(format: "%.0f", $0 * 1000) }.joined(separator: " ")) }
        return zip(frames, frames.dropFirst()).map { a, b in
            guard a.count == b.count, !a.isEmpty else { return 0 }
            var sum = 0
            for index in a.indices { sum += abs(Int(a[index]) - Int(b[index])) }
            return Double(sum) / Double(a.count)
        }
    }

    static func grey(_ image: CGImage) -> [UInt8]? {
        // A quarter of the size: enough to see a tile change, quick enough to keep up with the animation.
        let width = max(1, image.width / 4), height = max(1, image.height / 4)
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
    }

    /// A transition's change must be spread over frames: a change that lands in one frame is the pop itself.
    static func report(_ steps: [Double], _ title: String, _ check: (Bool, String) -> Void) {
        let total = steps.reduce(0, +), largest = steps.max() ?? 0
        let moving = steps.filter { $0 > total * 0.02 }.count
        // Every effect changes the column: one that doesn't never showed, or showed before the first frame (a pop too).
        guard total > 1 else { return check(false, "\(title) (it barely changes: \(String(format: "%.1f", total)))") }
        let index = steps.firstIndex(of: largest) ?? 0
        let beside = max(index > 0 ? steps[index - 1] : 0, index + 1 < steps.count ? steps[index + 1] : 0)
        let share = largest / total
        let spike = share > 0.2 && largest > beside * aboveNeighbours
        check(share <= largestShare && !spike,
              "\(title) (largest step \(Int(share * 100))% of the change, \(String(format: "%.1f", largest / max(beside, 0.01)))× its neighbours, over \(moving) frames)")
    }
}
#endif
