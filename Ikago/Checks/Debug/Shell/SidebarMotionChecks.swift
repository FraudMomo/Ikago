#if DEBUG
import AppKit
import Foundation
import SwiftUI

/// The sidebar changing form (Full, Icons, Hidden), the page assistant opening or the address bar moving above the page
/// resizes the page once, not every frame, on both engines. During the motion the host's right edge stays put, the page
/// keeps its place at the host's leading edge, and it is resized at most once; a page that shrinks takes its final width
/// as the animation ends, not a moment later. Afterwards it fills its card and the engine lays it out at that size
/// (`innerWidth`, `innerHeight`), also after changes that interrupt each other, and a Chromium page's layers are no
/// taller than its view: resized frame by frame they drifted, a little more with every move of the address bar, and cut
/// the page's top. See `ContentHost`.
@MainActor
enum SidebarMotionChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST sidebarmotion \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        let state = browser.state
        state.browserPreferences.sidebarCompact = nil
        state.browserPreferences.pageIntelligence = true
        state.sidebarVisible = true
        _ = state.newTab(url: base + "/find.html?motion")
        await pause(3000)
        guard let page = browser.activeController?.page, let host = SidebarMotionProbe.host(of: page.contentView) else { return finish(failures) }
        let engine = page is CEFWebTab ? "chromium" : "webkit"
        func frame(_ view: NSView) -> NSRect { view.convert(view.bounds, to: nil) }
        func inner(_ side: String = "Width") async -> CGFloat { CGFloat((try? await page.callAsync("return window.inner\(side)") as? NSNumber)?.doubleValue ?? -1) }
        /// The tallest layer in the page's own layer tree: Chromium's compositor layers, which drifted taller than the page
        /// when resized frame by frame. WebKit's tree holds the whole scrolled document, so it says nothing there.
        func tallestLayer(_ layer: CALayer?) -> CGFloat {
            guard let layer else { return 0 }
            return max(layer.bounds.height, (layer.sublayers ?? []).map { tallestLayer($0) }.max() ?? 0)
        }
        /// The page fills the host, the hold is gone, and the engine lays the page out at the host's width.
        func settled(_ name: String) async {
            await pause(500)
            check(page.contentView.bounds.size == host.bounds.size && abs(frame(page.contentView).minX - frame(host).minX) < 0.01, "\(engine) \(name): afterwards the page fills its card")
            check(host.layer?.masksToBounds != true, "\(engine) \(name): afterwards the page isn't clipped any more")
            let laidOut = await inner()
            check(abs(laidOut - host.bounds.width) <= 2, "\(engine) \(name): the engine lays the page out at its width (\(Int(laidOut)) vs \(Int(host.bounds.width)))")
            let laidOutHeight = await inner("Height")
            check(abs(laidOutHeight - host.bounds.height) <= 2, "\(engine) \(name): the engine lays the page out at its height (\(Int(laidOutHeight)) vs \(Int(host.bounds.height)))")
            check(abs(frame(page.contentView).maxY - frame(host).maxY) < 0.01, "\(engine) \(name): afterwards the page sits at its card's top")
            if page is CEFWebTab {
                let tallest = tallestLayer(page.contentView.layer)
                check(tallest <= host.bounds.height + 0.5, "\(engine) \(name): no layer is taller than the page (\(Int(tallest)) vs \(Int(host.bounds.height)))")
            }
        }

        // Changes that interrupt each other end in the right size, and the page is still resized rarely.
        for (name, gaps) in [("hide, show", [70]), ("hide, show, hide", [60, 90]), ("hide, show as the motion ends", [280])] {
            var sizes: Set<CGFloat> = [page.contentView.bounds.width]
            let wasVisible = state.sidebarVisible
            browser.toggleSidebar()
            for gap in gaps + [480] {
                for _ in 0..<(gap / 8) { await pause(8); sizes.insert(page.contentView.bounds.width) }
                if gap != 480 { browser.toggleSidebar() }
            }
            check(sizes.count <= 3, "\(engine) \(name): the page is resized rarely (\(sizes.sorted().map { String(Int($0)) }.joined(separator: ", ")))")
            await settled(name)
            if state.sidebarVisible != wasVisible { browser.toggleSidebar(); await pause(600) }
        }

        // Each change of the chrome beside the page, on its own.
        let changes: [(String, () -> Void)] = [("to icons", { browser.cycleSidebar() }), ("to hidden", { browser.cycleSidebar() }),
                                               ("to full", { browser.cycleSidebar() }), ("assistant open", { browser.togglePageAssistant() }),
                                               ("assistant close", { browser.togglePageAssistant() })]
        for (name, change) in changes {
            // The sidebar moves the card's leading edge, the assistant its trailing one; the other stays put.
            let assistant = name.hasPrefix("assistant")
            let fixedEdge: (NSRect) -> CGFloat = { assistant ? $0.minX : $0.maxX }
            let edge = fixedEdge(frame(host))
            let startWidth = host.bounds.width
            var sizes: Set<CGFloat> = [page.contentView.bounds.width]
            var edgeMoved = false, leadingDrifted = false
            var hostChanged = 0.0, pageResized = 0.0
            var previousHost = startWidth, previousPage = page.contentView.bounds.width
            let begin = CACurrentMediaTime()
            change()
            // Watch the motion frame by frame.
            for _ in 0..<60 {
                await pause(8)
                let time = (CACurrentMediaTime() - begin) * 1000
                let hostFrame = frame(host), pageFrame = frame(page.contentView)
                if abs(host.bounds.width - previousHost) > 0.001 { hostChanged = time; previousHost = host.bounds.width }
                let pageWidth = page.contentView.bounds.width
                if pageWidth != previousPage { pageResized = time; previousPage = pageWidth; sizes.insert(pageWidth) }
                if abs(fixedEdge(hostFrame) - edge) > 1 { edgeMoved = true }
                if abs(pageFrame.minX - hostFrame.minX) > 1 { leadingDrifted = true }
            }
            check(!edgeMoved, "\(engine) \(name): the page card's \(assistant ? "left" : "right") edge stays put during the motion")
            check(!leadingDrifted, "\(engine) \(name): the page keeps its place at the card's leading edge")
            check(sizes.count == 2, "\(engine) \(name): the page is resized once, not every frame (\(sizes.sorted().map { String(Int($0)) }.joined(separator: ", ")))")
            // A page that will grow takes its width at once; one that will shrink, as the motion ends.
            let shrinks = host.bounds.width < startWidth
            let timely = shrinks ? pageResized >= hostChanged - 16 && pageResized <= hostChanged + 80 : pageResized < 100
            check(timely, "\(engine) \(name): the page is resized \(shrinks ? "as the motion ends" : "at the start") (at \(Int(pageResized)) ms, the card last changed at \(Int(hostChanged)) ms)")
            await settled(name)
        }

        // The address bar moving above the page and back, as Settings does it. The page's height changes once each time,
        // and the same page keeps its top after many moves (each used to cut a little more of it off).
        let addressAbove = state.browserPreferences.addressAbovePage
        func moveAddress(_ above: Bool) { withAnimation(.ikago) { state.browserPreferences.addressAbovePage = above ? true : nil } }
        moveAddress(false)
        await pause(600)
        for round in 1...4 {
            for above in [true, false] {
                var heights: Set<CGFloat> = [page.contentView.bounds.height]
                moveAddress(above)
                for _ in 0..<60 { await pause(8); heights.insert(page.contentView.bounds.height) }
                check(heights.count <= 2, "\(engine) address \(above ? "above" : "in the sidebar") \(round): the page is resized once, not every frame (\(heights.sorted().map { String(Int($0)) }.joined(separator: ", ")))")
                await settled("address \(above ? "above" : "in the sidebar") \(round)")
            }
        }
        for (name, gaps) in [("address above, back", [70]), ("address above, back, above", [60, 90])] {
            var above = true
            moveAddress(above)
            for gap in gaps { await pause(gap); above.toggle(); moveAddress(above) }
            await settled(name)
            moveAddress(false)
            await pause(600)
        }
        state.browserPreferences.addressAbovePage = addressAbove

        // The bar above the page takes the page's own color, unless Settings turns that off.
        if let tab = state.activeTab {
            let theme = tab.themeColor, matching = state.browserPreferences.pageColoredBar
            state.browserPreferences.addressAbovePage = true
            tab.themeColor = NSColor(srgbRed: 0.1, green: 0.4, blue: 0.3, alpha: 1)
            state.browserPreferences.pageColoredBar = nil
            check(state.pageThemeColor != nil && state.pageBarPalette.nsTint != state.palette.nsTint, "the bar above the page takes the page's color")
            state.browserPreferences.pageColoredBar = false
            check(state.pageThemeColor == nil && state.pageBarPalette.nsTint == state.palette.nsTint, "turned off, the bar keeps the window's color")
            tab.themeColor = theme
            state.browserPreferences.pageColoredBar = matching
            state.browserPreferences.addressAbovePage = addressAbove
        }

        state.browserPreferences.pageIntelligence = nil
        finish(failures)
    }

    private static func finish(_ failures: Int) {
        print("IKTEST sidebarmotionchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
