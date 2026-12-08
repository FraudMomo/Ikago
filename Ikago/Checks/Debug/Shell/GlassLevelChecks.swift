#if DEBUG
import AppKit
import SwiftUI

/// Settings ▸ Appearance ▸ Liquid Glass: an older session's switch maps to the nearest level, each level reaches what it
/// should (the palette's answers and the glass the window really covers), the slider snaps to its detents, and the level
/// saves and comes back. Run it in a window with an active tab: `IKAGO_TEST_ACTIONS="wait:1;glasslevelchecks;quit"`.
@MainActor
enum GlassLevelChecks {
    static func run(_ c: BrowserWindowController) async {
        let state = c.state
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST glasslevel \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let original = state.snapshot()
        defer {
            c.closeFindBar()
            state.apply(original)
            print("IKTEST glasslevelchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
        }

        // An older session had a switch and a preference for the window's surface; unset, it was glass everywhere.
        func restored(glass: Bool?, surface: Bool?, level: GlassLevel? = nil) -> GlassLevel {
            var session = original
            session.ui = glass.map { UISettings(glass: $0, inset: 1, history: true, devTools: true) }
            session.browser = BrowserPreferences()
            session.browser?.glassWindow = surface
            session.browser?.glassLevel = level
            state.apply(session)
            return state.glassLevel
        }
        check(restored(glass: false, surface: nil) == .off && restored(glass: false, surface: false) == .off, "an older session with glass off is Off")
        check(restored(glass: true, surface: false) == .controls, "glass on the controls and overlays only is Controls")
        check(restored(glass: true, surface: nil) == .everywhere && restored(glass: true, surface: true) == .everywhere, "glass everywhere stays Everywhere")
        check(restored(glass: nil, surface: nil) == .everywhere, "a session without the setting keeps glass")
        check(restored(glass: false, surface: nil, level: .sidebar) == .sidebar, "a saved level wins over the older switch")
        _ = restored(glass: true, surface: false)
        check(state.browserPreferences.glassWindow == nil && state.browserPreferences.glassLevel == .controls, "the older preference is converted and cleared")

        // A level that comes from a file this build doesn't know is Everywhere, never a failure to read the session.
        let decoded = try? JSONDecoder().decode([GlassLevel].self, from: Data("[0,1,3,4,9]".utf8))
        check(decoded == [.off, .controls, .everywhere, .tabs, .everywhere],
              "saved levels keep their meaning as levels are added, and an unknown one reads as Everywhere")

        // What each level reaches: the palette's answers, and the glass the window really covers.
        state.sidebarVisible = true
        state.browserPreferences.sidebarTopTabs = nil
        state.browserPreferences.translucentSidebar = nil
        c.showFindBar()  // a card over the page
        let expected: [(GlassLevel, tabs: Bool, controls: Bool, surface: Bool, cards: Bool)] = [
            (.off, false, false, false, false), (.tabs, true, false, false, false), (.controls, true, true, false, false),
            (.sidebar, true, true, true, false), (.everywhere, true, true, true, true)]
        check(GlassLevel.allCases == expected.map(\.0), "the levels go Off, Tabs, Controls, Sidebar, Everywhere")
        var areas: [Int] = []
        for (level, tabs, controls, surface, cards) in expected {
            state.glassLevel = level
            let palette = state.palette
            check(palette.glassTabs == tabs && palette.forTabs.glass == tabs && palette.glass == controls
                  && state.glassSurface == surface && palette.glassCards == cards,
                  "\(level.name) reaches tabs=\(tabs) controls=\(controls) surface=\(surface) cards=\(cards)")
            check(palette.card.glassLevel == level, "\(level.name) reaches the content on a card too")
            try? await Task.sleep(for: .milliseconds(500))
            areas.append(glassArea(in: c.window?.contentView?.layer))
        }
        check(zip(areas, areas.dropFirst()).allSatisfy { $0 < $1 }, "each level draws more glass than the one before (\(areas) pt²)")
        c.closeFindBar()

        // The slider's detents: each is where its level is, a click or drag between snaps to the nearest, past the ends to the end.
        let positions = GlassLevel.allCases.map(GlassLevelSlider.position(of:))
        check(zip(positions, positions.dropFirst()).allSatisfy { $0 < $1 } && positions.first! > 0 && positions.last! < GlassLevelSlider.width,
              "the detents run left to right inside the track")
        check(GlassLevel.allCases.allSatisfy { GlassLevelSlider.level(at: GlassLevelSlider.position(of: $0)) == $0 }, "a detent is its own level")
        check(zip(positions, positions.dropFirst()).allSatisfy { low, high in
            GlassLevelSlider.level(at: low + (high - low) * 0.45) != GlassLevelSlider.level(at: low + (high - low) * 0.55)
        }, "the snap changes halfway between two detents")
        check(GlassLevelSlider.level(at: -50) == .off && GlassLevelSlider.level(at: 5000) == .everywhere, "past the ends it snaps to the end")

        // Saves and comes back, on disk's own format.
        for level in GlassLevel.allCases {
            state.glassLevel = level
            let session = state.snapshot()
            guard let data = try? JSONEncoder().encode(session), let back = try? JSONDecoder().decode(Session.self, from: data) else {
                check(false, "the session with \(level.name) encodes and decodes"); continue
            }
            state.glassLevel = level == .off ? .everywhere : .off
            state.apply(back)
            check(state.glassLevel == level && back.ui?.glass == (level != .off), "\(level.name) saves and comes back")
        }
    }

    /// The area, in points, the shown Liquid Glass covers under `root`: the system draws each glass effect as a backdrop
    /// layer, and one that is off keeps its layer with no size.
    private static func glassArea(in root: CALayer?) -> Int {
        guard let root, !root.isHidden else { return 0 }
        let isBackdrop = String(describing: type(of: root)).contains("Backdrop")
        let own = isBackdrop ? Int(root.bounds.width * root.bounds.height) : 0
        return own + (root.sublayers ?? []).reduce(0) { $0 + glassArea(in: $1) }
    }
}
#endif
