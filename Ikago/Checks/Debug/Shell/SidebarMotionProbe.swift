#if DEBUG
import AppKit
import Foundation
import SwiftUI

/// Looks at the sidebar's motion from the page's side. `sidebartimeline` samples the page host and the page every
/// millisecond or two through each change and prints when the host arrived and when the page was resized. `sidebarshots:<folder>`
/// saves window images at set delays after a change, to look for gaps and misplaced pages.
@MainActor
enum SidebarMotionProbe {
    private struct Sample { var time: Double; var host: CGRect; var page: CGRect; var lightX: Double; var lightAlpha: Double }

    /// The host that places the page (`ContentHost`).
    static func host(of page: NSView) -> NSView? {
        var view: NSView? = page
        while let current = view, !(current is ContentContainerView) { view = current.superview }
        return view
    }

    /// Each pair of changes undoes the other: the sidebar hides and shows, and the full sidebar becomes the rail and back, the page assistant opens and closes.
    private static func pairs(_ c: BrowserWindowController) -> [(String, String, () -> Void)] {
        c.state.browserPreferences.pageIntelligence = true
        return [("hide", "show", { c.toggleSidebar() }), ("to-icons", "to-full", { c.toggleCompactSidebar(nil) }),
                ("assistant-open", "assistant-close", { c.togglePageAssistant() }),
                ("address-above", "address-sidebar", { withAnimation(.ikago) { c.state.browserPreferences.addressAbovePage = c.state.browserPreferences.addressAbovePage == true ? nil : true } })]
    }

    static func timeline(_ c: BrowserWindowController, only: String = "") async {
        guard let page = c.activeController?.page?.contentView, let host = host(of: page) else { return }
        // `icons`: hiding and showing the icon rail; `tabs`: under Top Tabs, where the lights stay in the tab row.
        var only = only
        if only == "icons" { c.state.browserPreferences.sidebarCompact = true; only = "hide"; try? await Task.sleep(for: .milliseconds(600)) }
        if only == "tabs" { c.state.browserPreferences.sidebarTopTabs = true; only = "hide"; try? await Task.sleep(for: .milliseconds(500)) }
        for (first, second, toggle) in pairs(c) where only.isEmpty || first.hasPrefix(only) { for name in [first, second] {
            let start = CACurrentMediaTime()
            var samples: [Sample] = []
            let mode = "\(c.state.sidebarVisible ? (c.state.showsSidebarRail ? "rail" : "full") : "hidden")\(c.fullScreenControls.isShown ? "+drawn" : "")"
            toggle()
            while CACurrentMediaTime() - start < 0.9 {
                let hostFrame = host.convert(host.bounds, to: nil), pageFrame = page.convert(page.bounds, to: nil)
                // Widths come from the views' own bounds: converted frames carry rounding noise while the host moves.
                let (lightX, lightAlpha) = lights(c)
                samples.append(Sample(time: (CACurrentMediaTime() - start) * 1000, host: CGRect(x: hostFrame.minX, y: 0, width: host.bounds.width, height: 0),
                                      page: CGRect(x: pageFrame.minX, y: 0, width: page.bounds.width, height: 0), lightX: lightX, lightAlpha: lightAlpha))
                try? await Task.sleep(for: .milliseconds(2))
            }
            guard let last = samples.last else { continue }
            let hostArrived = samples.last { abs($0.host.width - last.host.width) > 0.5 }.map { $0.time } ?? 0
            var resizes: [String] = []
            var previous = samples[0].page.width
            for sample in samples where sample.page.width != previous {
                resizes.append(String(format: "%.0fms:%.0f->%.0f", sample.time, previous, sample.page.width))
                previous = sample.page.width
            }
            let trace = [20, 50, 80, 110, 140, 200, 300].compactMap { at in samples.first { $0.time >= Double(at) } }
                .map { String(format: "%.0fms[host %.0f+%.0f page %.0f+%.0f]", $0.time, $0.host.minX, $0.host.width, $0.page.minX, $0.page.width) }
            // The page's leading edge moves with the docked panel's trailing edge, so the lights keep the same distance from
            // their docked place as the edge keeps from its own. `off` is how far they are from that (positive: ahead).
            if first == "hide" {
                let dockedEdge = max(samples[0].host.minX, last.host.minX)
                let dockedLight = (samples[0].host.minX >= last.host.minX ? samples[0] : last).lightX
                let rows = [20, 50, 80, 110, 140, 200].compactMap { at in samples.first { $0.time >= Double(at) } }
                    .map { String(format: "%.0fms[edge %.0f light %.0f off %.0f a=%.2f]", $0.time, $0.host.minX, $0.lightX,
                                  $0.lightX - (dockedLight + $0.host.minX - dockedEdge), $0.lightAlpha) }
                print("IKTEST sidebarlights \(name) from=\(mode) \(rows.joined(separator: " "))")
            }
            print(String(format: "IKTEST sidebartimeline %@ hostArrived=%.0fms resizes=%@ trace=%@", name, hostArrived,
                         resizes.joined(separator: ","), trace.joined(separator: " ")))
            try? await Task.sleep(for: .milliseconds(300))
        } }
    }

    /// The close light's drawn place (its frame and the spring on its layer) and alpha now, whichever kind of light is on screen.
    private static func lights(_ c: BrowserWindowController) -> (Double, Double) {
        let view: NSView? = c.fullScreenControls.hostView ?? c.window?.standardWindowButton(.closeButton)
        guard let view, let layer = view.layer else { return (0, 0) }
        let shown = layer.presentation() ?? layer
        let slide = (shown.value(forKeyPath: "transform.translation.x") as? NSNumber)?.doubleValue ?? 0
        return (Double(view.frame.minX) + slide, Double(shown.opacity))
    }

    /// Interrupting changes, then how the engine's layout width follows the page's over the next seconds.
    static func rapid(_ c: BrowserWindowController) async {
        guard let page = c.activeController?.page, let host = host(of: page.contentView) else { return }
        func inner() async -> Int { Int((try? await page.callAsync("return window.innerWidth") as? NSNumber)?.doubleValue ?? -1) }
        for (name, gaps) in [("hide-show", [70]), ("hide-show-hide", [60, 90]), ("hide-only", [])] {
            c.toggleSidebar()
            for gap in gaps { try? await Task.sleep(for: .milliseconds(gap)); c.toggleSidebar() }
            let start = CACurrentMediaTime()
            var line = ""
            for at in [100, 300, 600, 1000, 2000] {
                try? await Task.sleep(for: .milliseconds(Int(Double(at) - (CACurrentMediaTime() - start) * 1000)))
                line += " +\(at)ms[host \(Int(host.bounds.width)) page \(Int(page.contentView.bounds.width)) engine \(await inner())]"
            }
            let (lightX, lightAlpha) = lights(c)
            print("IKTEST sidebarrapid \(name)\(line) lights[x=\(Int(lightX)) alpha=\(lightAlpha) sidebar=\(c.state.sidebarVisible ? "shown" : "hidden") moving=\(c.window?.standardWindowButton(.closeButton).map { c.lightsMotion.isMoving($0) } ?? false)]")
            if !c.state.sidebarVisible { c.toggleSidebar(); try? await Task.sleep(for: .milliseconds(800)) }
        }
    }


    /// `addressprobe:<toggles>`: switches the address bar between the sidebar and above the page as Settings does
    /// (animated), and prints where the page's views and layers are after each switch.
    static func addressSwitch(_ c: BrowserWindowController, toggles: Int, animated: Bool = true) async {
        guard let page = c.activeController?.page, let host = host(of: page.contentView) else { return }
        func describe(_ label: String) async {
            let view = page.contentView
            let inner = (try? await page.callAsync("return window.innerHeight + ',' + window.innerWidth + ',' + document.elementFromPoint(20, 3)?.id") as? String) ?? "?"
            func f(_ r: NSRect) -> String { "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height))" }
            var line = "IKTEST addressprobe \(label) host[\(f(host.frame)) bounds \(f(host.bounds))] page[\(f(view.frame)) flipped=\(view.isFlipped)] inner=\(inner)"
            func tree(_ layer: CALayer, _ depth: Int) -> String {
                let kids = (layer.sublayers ?? []).map { tree($0, depth + 1) }.joined(separator: " ")
                return "\(type(of: layer))(\(f(layer.frame)) b\(f(layer.bounds)) p\(Int(layer.position.x)),\(Int(layer.position.y)) m=\(layer.masksToBounds ? 1 : 0)\(kids.isEmpty ? "" : " " + kids))"
            }
            for (index, child) in view.subviews.enumerated() {
                line += " child\(index)[\(f(child.frame)) mask=\(child.autoresizingMask.rawValue) \(child.layer.map { tree($0, 0) } ?? "nolayer")]"
            }
            print(line)
        }
        await describe("start")
        for index in 1...toggles {
            let above = c.state.browserPreferences.addressAbovePage != true
            var heights: Set<CGFloat> = []
            if animated { withAnimation(.ikago) { c.state.browserPreferences.addressAbovePage = above ? true : nil } }
            else { c.state.browserPreferences.addressAbovePage = above ? true : nil }
            for _ in 0..<150 { try? await Task.sleep(for: .milliseconds(8)); heights.insert(page.contentView.bounds.height) }
            print("IKTEST addressprobe heights=\(heights.count)")
            await describe("\(index) \(above ? "above" : "sidebar")")
        }
    }

    static func shots(_ c: BrowserWindowController, arg: String) async {
        guard let window = c.window else { return }
        let parts = arg.split(separator: ",").map(String.init)
        let folder = parts[0]
        let delays = parts.dropFirst().compactMap { Int($0) }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for (first, second, toggle) in pairs(c) {
            for delay in delays.isEmpty ? [0, 30, 60, 90, 120, 160, 220, 400] : delays {
                for name in [first, second] {
                    toggle()
                    if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                    PeekShot.save(window: window.windowNumber, to: "\(folder)/\(name)-\(String(format: "%03d", delay)).png")
                    try? await Task.sleep(for: .milliseconds(700))
                }
            }
        }
    }
}
#endif
