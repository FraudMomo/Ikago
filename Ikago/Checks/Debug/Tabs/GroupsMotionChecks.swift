#if DEBUG
import AppKit
import SwiftUI

/// The sidebar's groups bar and the ways groups fold, hide and come back: Hide All Groups hides each group, the color
/// pill's edge is a saved choice that unset leaves on, and the groups shown again after Tuck Groups Away slide to their places with their spacing at every frame.
@MainActor
enum GroupsMotionChecks {
    /// What each probe step does when the capture starts.
    static func change(_ name: String, _ state: BrowserState) -> () -> Void {
        switch name {
        case "show": { withAnimation(.ikago) { state.setSpaceGroupsHidden(false) } }
        case "fold": { withAnimation(.groupDisclosure) { state.setSpaceGroupsOpen(false) } }
        case "unfold": { withAnimation(.groupDisclosure) { state.setSpaceGroupsOpen(true) } }
        default: {}
        }
    }

    static func run(_ c: BrowserWindowController) async {
        let state = c.state, original = state.snapshot(), size = c.window?.contentView?.bounds.size
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST groupsmotion \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        defer {
            state.apply(original)
            if let size { c.window?.setContentSize(size) }
            print("IKTEST groupsmotionchecks \(failures == 0 ? "PASS" : "FAIL")")
        }
        guard let window = c.window else { check(false, "a window"); return }
        state.browserPreferences.sidebarTopTabs = nil
        state.sidebarVisible = true; state.glassLevel = .off; state.colorMode = .light
        state.groupLabelStyle = .colorPill
        GroupDisclosureProbe.seed(c, perGroup: 2)
        for folder in state.spaceFolders { state.setFolderTag(folder.id, to: .blue) }
        let groups = state.spaceFolders.map(\.id)
        try? await Task.sleep(for: .milliseconds(800))

        // Hide All Groups (the bar's close button): each group hides as its own Hide does, and comes back from Hidden Groups.
        TabGroupsMenu.hideAll(state.listedFolders, state: state, commands: c)
        check(state.listedFolders.isEmpty && Set(state.closedFolders.map(\.id)) == Set(groups), "Hide All Groups hides every group, as the Tab Groups menu does")
        for id in groups { state.reopenFolder(id, selecting: false) }
        check(state.listedFolders.map(\.id) == groups, "and they come back in their places")

        // The color pill's edge: unset shows it, off is saved and read back, on clears it again.
        check(state.groupsShowColorEdge && state.browserPreferences.groupColorEdge == nil, "the pill's color edge is on while nothing is saved")
        state.groupsShowColorEdge = false
        let saved = try? JSONDecoder().decode(BrowserPreferences.self, from: JSONEncoder().encode(state.browserPreferences))
        check(saved?.groupColorEdge == false, "turning it off is saved")
        state.groupsShowColorEdge = true
        check(state.browserPreferences.groupColorEdge == nil, "turning it on saves nothing")
        let old = try? JSONDecoder().decode(BrowserPreferences.self, from: Data("{}".utf8))
        check(old?.groupColorEdge == nil, "a profile saved before the choice keeps the edge")

        // Groups shown again after Tuck Groups Away: shut pills slide to their places, a pill's own height and the gap
        // between pills the same at every frame (an essentials row that changed height after the rows began to slide left
        // the pills closer than their spacing, and they jumped when it ended).
        window.setContentSize(NSSize(width: 1100, height: 750))
        state.setSpaceGroupsOpen(false)
        try? await Task.sleep(for: .milliseconds(800))
        let band = 120...420, column = 150
        // A shut group's pill is the first run of 32 points of one color down the column (no other row is that tall).
        func pillRed() async -> Int? {
            guard let column = await GroupsShowProbe.record(c, doing: {}, column: column, rows: band, captures: 1).first?.column else { return nil }
            var start = 0
            for y in 1...column.count {
                if y == column.count || column[y] != column[start] {
                    if y - start == 32 { return column[start] }
                    start = y
                }
            }
            return nil
        }
        guard let red = await pillRed() else { check(false, "a pill is on screen"); return }
        state.setSpaceGroupsHidden(true)
        try? await Task.sleep(for: .milliseconds(1200))
        let samples = await GroupsShowProbe.record(c, doing: change("show", state), column: column, rows: band, captures: 40)
        func pills(_ sample: GroupsShowProbe.Sample) -> [ClosedRange<Int>] { GroupsShowProbe.runs(sample.column, lit: red).filter { $0.count >= 12 } }
        let final = samples.last.map(pills) ?? []
        check(final.count == groups.count && final.allSatisfy { $0.count == 32 }, "the groups end as \(groups.count) pills of 32 points (\(final.map(\.count)))")
        let ends = zip(final, final.dropFirst()).map { $1.lowerBound - $0.upperBound - 1 }
        check(!ends.isEmpty && ends.allSatisfy { $0 == 2 }, "with the list's 2 point gap between them (\(ends))")
        // Pills sliding in from above are cut off by the essentials row, so a pill is measured only below the first one's
        // place; the closest two tops come, and the third pill's top is followed to the end.
        let place = final.first?.lowerBound ?? 0
        var closest = Int.max, tallest = 0
        var thirds: [Int] = []
        for sample in samples {
            let found = pills(sample)
            tallest = max(tallest, found.map(\.count).max() ?? 0)
            let whole = found.filter { $0.lowerBound > place + 1 }
            for (above, below) in zip(whole, whole.dropFirst()) { closest = min(closest, below.lowerBound - above.lowerBound) }
            if found.count == groups.count, let last = found.last { thirds.append(last.lowerBound) }
        }
        check(closest >= 33 && tallest <= 33, "at every frame of the show, pills sit 34 points apart and none is stretched (closest \(closest), tallest \(tallest))")
        // No jump at the end: once the last pill is near its place it moves a few points a frame, not in one step.
        let endTop = final.last?.lowerBound ?? 0
        var jump = 0
        for (before, after) in zip(thirds, thirds.dropFirst()) where abs(before - endTop) <= 30 { jump = max(jump, abs(after - before)) }
        check(!thirds.isEmpty && jump <= 8, "and the pills glide into place without a jump at the end (largest step near it \(jump) points)")
    }
}
#endif
