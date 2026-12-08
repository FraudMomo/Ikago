#if DEBUG
import AppKit
import SwiftUI

/// The sidebar's Space dots collapse: a click on the current Space's dot folds the others into small dots and opens them
/// again (animated, saved, unset leaves them all shown), a small dot switches Space and the row follows, and dragging
/// reorders by each dot's own length.
@MainActor
enum SpaceBarChecks {
    static func run(_ c: BrowserWindowController) async {
        let state = c.state, original = state.snapshot(), size = c.window?.contentView?.bounds.size
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST spacebar \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        defer {
            state.apply(original)
            if let size { c.window?.setContentSize(size) }
            print("IKTEST spacebarchecks \(failures == 0 ? "PASS" : "FAIL")")
        }
        guard c.window != nil else { check(false, "a window"); return }
        c.window?.setContentSize(NSSize(width: 1100, height: 750))
        state.browserPreferences.sidebarTopTabs = nil
        state.sidebarVisible = true; state.glassLevel = .off; state.colorMode = .light
        for (name, symbol) in [("Work", "briefcase"), ("Play", "gamecontroller"), ("Read", "book"), ("Shop", "cart"), ("Travel", "airplane")] {
            state.createSpace(name: name, symbol: symbol, isolated: false)
        }
        let spaces = state.spaces.map(\.id)
        state.switchSpace(spaces[0])
        state.spacesCollapsed = false
        try? await Task.sleep(for: .milliseconds(600))
        func frame(_ name: String) -> CGRect? { LayoutChecks.frames[name] }
        func width() -> CGFloat { frame("space-bar")?.width ?? 0 }
        func dot(_ id: UUID) -> CGFloat { frame("space-dot-\(id)")?.width ?? 0 }
        let full = width()
        check(spaces.count == 6 && spaces.allSatisfy { dot($0) == SpaceBar.fullSize }, "every Space shows in full by default (\(dot(spaces[1])) pt each)")
        check(state.browserPreferences.spacesCollapsed == nil, "nothing is saved while they are all shown")

        // A click on the current Space folds the others, with an animation that takes several frames.
        // The layout frames jump to the end; the picture shows the motion: the row is centered, so as it narrows the first
        // mark drawn (the current Space's circle) moves in from the left.
        func left(_ sample: GroupsShowProbe.Sample) -> CGFloat {
            let seen = sample.column.filter { $0 >= 0 }
            let background = Dictionary(grouping: seen, by: { $0 }).max { $0.value.count < $1.value.count }?.key ?? 0
            return CGFloat(sample.column.firstIndex { $0 >= 0 && abs($0 - background) > 8 } ?? 0)
        }
        let bar = frame("space-bar") ?? .zero
        let row = Int(bar.midY), columns = Int(bar.minX) - 20...Int(bar.maxX) + 20
        let samples = await GroupsShowProbe.record(c, doing: { SpaceBar.choose(spaces[0], state: state, reduceMotion: false) },
                                                   row: row, columns: columns, captures: 16)
        let lefts = samples.map(left)
        try? await Task.sleep(for: .milliseconds(500))
        let folded = width()
        check(state.activeSpaceID == spaces[0] && state.spacesCollapsed, "clicking the current Space collapses the others and keeps it current")
        check(dot(spaces[0]) == SpaceBar.fullSize && spaces.dropFirst().allSatisfy { dot($0) == SpaceBar.smallSize },
              "the current Space stays in full and the others are small dots (\(spaces.dropFirst().map { dot($0) }))")
        let expected = SpaceBar.fullSize + 2 * SpaceBar.collapsedMargin + 5 * SpaceBar.smallSize
        check(abs(folded - expected) < 1 && folded < full - 100, "the row is \(Int(folded)) pt wide instead of \(Int(full))")
        check(lefts.contains { $0 > (lefts.first ?? 0) + 6 && $0 < (lefts.last ?? 0) - 6 },
              "the collapse is animated, not at once (the row's left edge drawn at \(lefts.map { Int($0) }))")
        check(state.browserPreferences.spacesCollapsed == true, "the choice is saved")
        let saved = try? JSONDecoder().decode(BrowserPreferences.self, from: JSONEncoder().encode(state.browserPreferences))
        check(saved?.spacesCollapsed == true, "and read back")
        let old = try? JSONDecoder().decode(BrowserPreferences.self, from: Data("{}".utf8))
        check(old?.spacesCollapsed == nil, "a profile saved before it keeps every Space in full")

        // A small dot switches to its Space; the collapsed state stays and the row follows.
        SpaceBar.choose(spaces[3], state: state, reduceMotion: false)
        try? await Task.sleep(for: .milliseconds(500))
        check(state.activeSpaceID == spaces[3] && state.spacesCollapsed, "clicking a small dot switches to its Space and keeps the others folded")
        check(dot(spaces[3]) == SpaceBar.fullSize && dot(spaces[0]) == SpaceBar.smallSize && abs(width() - folded) < 1,
              "the new current Space opens and the old one folds (row \(Int(width())) pt)")

        // Unfold again; Reduce Motion does it at once.
        SpaceBar.choose(spaces[3], state: state, reduceMotion: true)
        try? await Task.sleep(for: .milliseconds(300))
        check(!state.spacesCollapsed && state.browserPreferences.spacesCollapsed == nil && abs(width() - full) < 1,
              "clicking the current Space again shows them all, and saves nothing")

        // Dragging: dots of different lengths. Extents: 34, 18 each, with the current one first.
        let extents: [CGFloat] = [34, 18, 18, 18, 18, 18]
        func target(from: Int, by distance: CGFloat) -> Int { SpaceDrag(id: spaces[from], from: from, translation: distance).target(extents: extents) }
        check(target(from: 0, by: 0) == 0 && target(from: 0, by: 5) == 0, "a dot dragged a little stays")
        check(target(from: 0, by: 20) == 1 && target(from: 0, by: 60) == 3, "the current Space dragged right passes small dots by their own length")
        check(target(from: 3, by: -20) == 2 && target(from: 3, by: -60) == 0, "a small dot dragged left needs most of the current Space's length to pass it")
        check(target(from: 2, by: -500) == 0 && target(from: 2, by: 500) == 5, "a drag past either end stops at the end")
        let even = Array(repeating: CGFloat(34), count: 6)
        check((0..<6).allSatisfy { from in [-70, -34, -10, 0, 10, 34, 70].allSatisfy { d in
            let want = min(max(from + Int((CGFloat(d) / 34).rounded()), 0), 5)
            return SpaceDrag(id: spaces[from], from: from, translation: CGFloat(d)).target(extents: even) == want } }, "with equal dots it is the old rule: one place per dot's length")
    }
}
#endif
