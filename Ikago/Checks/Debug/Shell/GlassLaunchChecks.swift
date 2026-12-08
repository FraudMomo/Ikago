#if DEBUG
import AppKit
import SwiftUI

/// Liquid Glass shows from the first frames of a launch, not only after the setting is toggled: the sidebar's selected
/// tab, drawn right after launch, is the same picture as after Liquid Glass is turned off and on again (which makes
/// every glass view anew), and it is not the flat fill that glass off draws. Run it first in a launch, with a window that
/// has an active tab (a restored session or the new one): `IKAGO_TEST_ACTIONS="wait:1;glasslaunchchecks;quit"`.
@MainActor
enum GlassLaunchChecks {
    static func run(_ c: BrowserWindowController) async {
        let state = c.state
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST glasslaunch \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let original = state.snapshot()
        defer {
            state.apply(original)
            print("IKTEST glasslaunchchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
        }
        guard let window = c.window, let content = window.contentView, let id = state.activeTabID else { check(false, "a window with an active tab"); return }
        state.browserPreferences.sidebarTopTabs = nil
        state.sidebarVisible = true
        check(state.glassLevel != .off, "the launch has Liquid Glass on")
        // The selected row's picture: its recorded frame (window coordinates, top left) out of the window's image.
        func picture() async -> (pixels: [UInt8], size: CGSize)? {
            try? await Task.sleep(for: .milliseconds(1800))
            guard let frame = LayoutChecks.frames["sidebar-tab-\(id)"] else { return nil }
            typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
            guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
                  let image = unsafeBitCast(symbol, to: Capture.self)(.null, 8, UInt32(window.windowNumber), 1 | 16)?.takeRetainedValue() else { return nil }
            let scale = CGFloat(image.width) / content.bounds.width
            let rect = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale).integral
            guard let part = image.cropping(to: rect), let data = NSBitmapImageRep(cgImage: part).bitmapData else { return nil }
            return (Array(UnsafeBufferPointer(start: data, count: part.bytesPerRow * part.height)), rect.size)
        }
        func difference(_ a: [UInt8], _ b: [UInt8]) -> Int { zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 255 }

        guard let fresh = await picture() else { check(false, "the selected tab's row is drawn"); return }
        state.glassLevel = .off
        guard let flat = await picture() else { check(false, "the flat row is drawn"); return }
        state.glassLevel = .everywhere
        guard let again = await picture() else { check(false, "the glass row is drawn again"); return }
        check(difference(fresh.pixels, flat.pixels) > 6, "the selected row with glass on isn't the flat fill (differs by \(difference(fresh.pixels, flat.pixels)))")
        check(fresh.size == again.size && difference(fresh.pixels, again.pixels) <= 3,
              "right after launch it is the picture a toggle gives (differs by \(difference(fresh.pixels, again.pixels)))")
    }
}
#endif
