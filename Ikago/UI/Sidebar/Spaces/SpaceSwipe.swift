import AppKit
import SwiftUI

/// The next or previous Space while a swipe shows it: a read-only copy of the window's state there
/// (`BrowserState(previewing:of:)`), which its list is drawn from, beside the real one.
@MainActor
final class SpaceSwipeNeighbour {
    let step: Int
    let state: BrowserState
    let chrome = ChromeModel()

    init(step: Int, state: BrowserState) {
        self.step = step
        self.state = state
    }
}

/// A two-finger swipe between Spaces over the sidebar, like paging: the window stays where it is (the sidebar's frame, its
/// top row and foot, the page card), and what belongs to the Space moves with the fingers. The Space's list slides and the
/// next Space's list comes in beside it, live; the pages slide in step and the next Space's page comes in beside them
/// (`SpacePageSwipe`); the window's color blends toward the next Space's. Letting go past a third of the way (or flicking)
/// carries on to the next Space at its own pace, and the window becomes that Space once its list and page are in
/// place, so nothing swaps on screen. Otherwise everything springs back. At the first and last Space the list only gives
/// a little. With Reduce Motion nothing follows the fingers: the Space changes on lift.
///
/// One per window (`ChromeModel.spaceSwipe`), observed only by the lists it moves (`SpaceSwipeContent`). The gesture
/// (`SpaceSwipeGesture`, the window's own) calls `begin`, `track`, `end`; checks call the same.
@MainActor
@Observable
final class SpaceSwipe {
    /// How far the fingers have taken the Space from rest, in points of `width`; negative toward the next Space.
    private(set) var offset: CGFloat = 0
    /// The same as a share of the way to the next Space: each column (the full sidebar's list, the rail's, its Show
    /// Names panel) and the pages move that share of their own width, so they all arrive together.
    var share: CGFloat { offset / travel }
    /// The Space coming in beside this one, while the fingers go toward one.
    private(set) var neighbour: SpaceSwipeNeighbour?

    @ObservationIgnored private weak var state: BrowserState?
    @ObservationIgnored private weak var stage: WindowBackgroundView?
    @ObservationIgnored private weak var content: WebContentViewController?
    @ObservationIgnored private var pages: SpacePageSwipe?
    /// The fingers' travel to the next Space: the full sidebar's width in every layout, so the rail's narrow column asks
    /// as long a swipe as the full sidebar does.
    @ObservationIgnored private(set) var width: CGFloat = 240
    @ObservationIgnored private(set) var isTracking = false { didSet { if isTracking != oldValue { busyChanged(was: oldValue || isSettling) } } }
    @ObservationIgnored private(set) var isSettling = false { didSet { if isSettling != oldValue { busyChanged(was: isTracking || oldValue) } } }
    @ObservationIgnored private var reducesMotion = false
    @ObservationIgnored private var settling: Task<Void, Never>?
    /// The fingers on the trackpad, for every sidebar of the window.
    @ObservationIgnored let gesture = SpaceSwipeGesture()
    /// The fingers let go toward this Space, in these colors: its name shows now, not once the motion has carried on.
    @ObservationIgnored var onCommit: ((SpaceProfile, Palette) -> Void)?
    /// Called immediately when `isBusy` flips so hover overlays step aside on frame 1 instead of waiting for a poll.
    @ObservationIgnored var onBusyChange: (() -> Void)?
    private func busyChanged(was: Bool) { if was != isBusy { onBusyChange?() } }
    /// A swipe is on; another gesture waits.
    var isBusy: Bool { isTracking || isSettling }

    /// Past this share of the width on lift, the Space changes; so does a flick faster than `flickSpeed` (points per second).
    static let commitShare: CGFloat = 1 / 3
    static let flickSpeed: CGFloat = 300
    /// The most the list gives at the first or last Space, in points.
    static let edgeGive: CGFloat = 24
    /// Between a Space's list and the next one's.
    static let gap: CGFloat = 16
    /// How the motion carries on after the fingers lift: at the fingers' speed toward where it's going, within limits
    /// (points per second at its fastest, in the list's points, the same as `SpaceSwipeGesture.fastestFollow`): never
    /// slower than `slowestLanding`, so a slow drag past a third still lands briskly, and never faster than
    /// `fastestLanding`, so a hard flick lands no faster than a normal one. The lists (SwiftUI), the pages and the color
    /// (Core Animation) run the same curve, so they stay together and end together.
    static let slowestLanding: Double = 600
    static let fastestLanding: Double = 2000
    /// However little or much is left, a landing takes this long at least and at most: never a wait (the system's own
    /// Space swipe takes about 0.3 s, felt as a delay), so with much of the way left it goes faster than `fastestLanding`.
    static let shortest: Double = 0.12
    static let longest: Double = 0.2
    /// From a standstill it leaves gently (half the average speed), peaks at about 1.7 times the average (`peak`) rather
    /// than bursting in the middle, and eases into place; a flick's speed raises its start (`settle`).
    private static let curve = (x1: 0.25, y1: 0.125, x2: 0.45, y2: 1.0)
    private static let peak = 1.7

    #if DEBUG
    /// Checks swipe as with Reduce Motion on, which only the person's settings can turn on for real.
    static var pretendsReducedMotion = false
    /// Called when the next Space's list and page are in place, just before the window becomes that Space.
    static var onLanding: (() -> Void)?
    #endif

    func attach(window: NSWindow, state: BrowserState, stage: WindowBackgroundView, content: WebContentViewController) {
        gesture.attach(to: window, swipe: self)
        self.state = state
        self.stage = stage
        self.content = content
        pages = SpacePageSwipe(surface: content.pageArea, content: content)
    }

    /// How far a list travels for the next one to take its place.
    var travel: CGFloat { width + Self.gap }

    /// The Space `step` away from this one (-1 previous, +1 next), if there is one: the row doesn't wrap under the fingers.
    private func space(_ step: Int) -> UUID? {
        guard let state, let index = state.spaces.firstIndex(where: { $0.id == state.activeSpaceID }),
              state.spaces.indices.contains(index + step) else { return nil }
        return state.spaces[index + step].id
    }

    // MARK: Following the fingers

    /// Starts a swipe; the fingers go `width` to the next Space (the full sidebar's width unless checks say). False while
    /// another is still settling.
    @discardableResult
    func begin(width: CGFloat? = nil) -> Bool {
        guard !isBusy, let state else { return false }
        self.width = max(48, width ?? CGFloat(state.sidebarWidth))
        isTracking = true
        reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #if DEBUG
        reducesMotion = reducesMotion || Self.pretendsReducedMotion
        #endif
        place(0)
        return true
    }

    /// The fingers have moved `distance` points from where the swipe began (negative: leftward, toward the next Space).
    func track(distance: CGFloat) {
        guard isTracking, !reducesMotion else { return }
        let step = distance < 0 ? 1 : -1
        if distance != 0 { show(step) }
        place(space(step) == nil ? Self.rubberBand(distance) : max(-travel, min(travel, distance)))
    }

    /// The same, as a share of the width (checks and the driver).
    func track(share: CGFloat) { track(distance: share * width) }

    /// A list's pull past the last Space: it gives less the further it goes, and never past `edgeGive`.
    static func rubberBand(_ distance: CGFloat) -> CGFloat {
        let give = (1 - 1 / (abs(distance) * 0.55 / edgeGive + 1)) * edgeGive
        return distance < 0 ? -give : give
    }

    /// The fingers lifted after `distance` points, moving at `velocity` points per second (negative: leftward).
    func end(distance: CGFloat, velocity: CGFloat) {
        guard isTracking else { return }
        isTracking = false
        let step = distance < 0 ? 1 : -1
        let flickOn = abs(velocity) > Self.flickSpeed && velocity.sign == distance.sign
        let flickBack = abs(velocity) > Self.flickSpeed && velocity.sign != distance.sign
        let commits = distance != 0 && space(step) != nil && ((abs(distance) > width * Self.commitShare && !flickBack) || flickOn)
        if commits { commit(step, velocity: velocity) } else { springBack(velocity: velocity) }
    }

    /// The same, from where the list is now (checks and the driver).
    func end(velocity: CGFloat) { end(distance: offset, velocity: velocity) }

    /// The gesture was interrupted (a cancelled touch): home.
    func cancel() {
        guard isTracking else { return }
        isTracking = false
        springBack()
    }

    // MARK: The next Space

    /// Brings the Space `step` away in beside this one: its list (drawn from a copy of the state there), its page, its color.
    private func show(_ step: Int) {
        guard neighbour?.step != step, let state, let id = space(step) else { return }
        let copy = BrowserState(previewing: id, of: state)
        neighbour = SpaceSwipeNeighbour(step: step, state: copy)
        pages?.show(step: step, tabID: copy.activeTabID, dark: copy.isDark)
    }

    // MARK: Moving

    /// Everything at `offset` at once: the lists, the pages (the same share of their own width) and the color.
    private func place(_ offset: CGFloat) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { self.offset = offset }
        pages?.move(share: share)
        tint(share: abs(offset) / travel)
    }

    /// The window's color `share` of the way from this Space's to the one coming in.
    private func tint(share: CGFloat, animation: CABasicAnimation? = nil) {
        guard let state, let stage else { return }
        let here = state.palette.nsTint
        let there = neighbour.map { $0.state.palette.nsTint } ?? here
        stage.blendTint(here.blended(withFraction: min(1, max(0, share)), of: there) ?? here,
                        translucentSidebar: state.browserPreferences.translucentSidebar == true, animation: animation)
    }

    /// Carries everything to `target` points at the fingers' speed (`velocity`) within the landing's limits, then `done`.
    private func settle(to target: CGFloat, velocity: CGFloat, then done: @escaping @MainActor () -> Void) {
        isSettling = true
        let distance = Double(target - offset)
        // The fingers' speed toward the target only; a flick the other way lands at the slowest.
        let toward = distance * Double(velocity) > 0 ? abs(Double(velocity)) : 0
        let speed = min(Self.fastestLanding, max(Self.slowestLanding, toward))
        // The curve peaks at `peak` times its average speed: that peak is the landing's speed.
        let duration = abs(distance) < 1 ? 0.01 : min(Self.longest, max(Self.shortest, Self.peak * abs(distance) / speed))
        // It leaves at the fingers' speed (within the landing's), as a share of its average, so letting go never dips; from
        // a standstill it leaves gently.
        let average = abs(distance) / duration
        let (x1, x2, y2) = (Self.curve.x1, Self.curve.x2, Self.curve.y2)
        let y1 = x1 * max(Self.curve.y1 / x1, min(toward, speed) / max(average, 1))
        func curve(_ keyPath: String) -> CABasicAnimation {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(controlPoints: Float(x1), Float(y1), Float(x2), Float(y2))
            return animation
        }
        pages?.animate(to: target / travel, animation: curve("sublayerTransform"))
        tint(share: abs(target) / travel, animation: curve("backgroundColor"))
        withAnimation(.timingCurve(x1, y1, x2, y2, duration: duration)) { offset = target }
        // The swipe keeps its own time rather than waiting on SwiftUI's completion, which a sidebar rebuilt meanwhile (a
        // layout or hover mode changed) may never call: the swipe then stayed half done and refused every other.
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, self?.isSettling == true else { return }
            done()
        }
    }

    private func springBack(velocity: CGFloat = 0) {
        guard offset != 0, !reducesMotion else { return finish() }
        settle(to: 0, velocity: velocity) { [weak self] in self?.finish() }
    }

    /// Back at rest. `landed`: the window has just become the next Space.
    private func finish(landed: Bool = false) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            offset = 0
            neighbour = nil
        }
        pages?.end(landed: landed)
        tint(share: 0)
        settling?.cancel()
        settling = nil
        isSettling = false
    }

    // MARK: Switching

    private func commit(_ step: Int, velocity: CGFloat) {
        guard let state, let target = space(step) else { return finish() }
        if reducesMotion {
            finish()
            state.switchSpace(target)
            return
        }
        if let next = neighbour?.state { onCommit?(next.activeSpace, next.palette) }
        settle(to: -CGFloat(step) * travel, velocity: velocity) { [weak self] in self?.land(in: target) }
    }

    /// The next Space's list and page are where the window's own will be: the window becomes that Space under them, and
    /// they go in the same frame, so nothing on screen changes.
    private func land(in space: UUID) {
        guard let state, state.spaces.contains(where: { $0.id == space }) else { return finish() }
        #if DEBUG
        Self.onLanding?()
        #endif
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { state.switchSpace(space) }
        content?.showSpaceNow()
        if let stage { stage.apply(state.palette, translucentSidebar: state.browserPreferences.translucentSidebar == true, animated: false) }
        finish(landed: true)
    }
}

/// The part of the sidebar that belongs to the Space (pins and tabs). While swiping it follows the fingers, and the next
/// Space's (the same view, drawn for a copy of the state there) comes in beside it; both are clipped to the column, so
/// nothing slides over the sidebar's edge. Only the small modifiers below read the offset: as the fingers move, the lists
/// are moved, never drawn again.
struct SpaceSwipeContent<Content: View>: View {
    let swipe: SpaceSwipe
    let state: BrowserState
    let chrome: ChromeModel
    @ViewBuilder let content: (BrowserState, ChromeModel) -> Content

    var body: some View {
        content(state, chrome)
            .modifier(SpaceSwipeShift(swipe: swipe, step: 0))
            .overlay {
                if let neighbour = swipe.neighbour {
                    content(neighbour.state, neighbour.chrome)
                        .environment(\.colorScheme, neighbour.state.palette.surfaceIsDark ? .dark : .light)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .modifier(SpaceSwipeShift(swipe: swipe, step: neighbour.step))
                }
            }
            .modifier(SpaceSwipeClip(swipe: swipe))
    }
}

/// A list's place in a swipe: the swipe's share of its own width, plus `step` lists over for the next Space's.
private struct SpaceSwipeShift: ViewModifier {
    let swipe: SpaceSwipe
    let step: Int

    func body(content: Content) -> some View {
        content.visualEffect { [share = swipe.share, step, gap = SpaceSwipe.gap] effect, proxy in
            effect.offset(x: (share + CGFloat(step)) * (proxy.size.width + gap))
        }
    }
}

/// Clipped to the column only while a swipe moves: at rest, rows keep their shadows and lifts past its edge.
private struct SpaceSwipeClip: ViewModifier {
    let swipe: SpaceSwipe

    func body(content: Content) -> some View {
        content.clipShape(Rectangle().inset(by: swipe.offset != 0 || swipe.neighbour != nil ? 0 : -4000))
    }
}
