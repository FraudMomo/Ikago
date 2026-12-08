import AppKit
import SwiftUI

/// Per window: the icon sidebar's hover effects (`RailHover`) as one small state machine.
///
/// ```text
///            pointer on a still rail            delay passed, rail still
///   idle ─────────────────────────────▶ arming ─────────────────────────▶ open ◀──────┐
///    ▲                                    │ pointer off the rail          │ pointer   │ pointer back
///    │◀───────────────────────────────────┘                               │ left      │ in its zone
///    │                                                                    ▼           │
///    │          settled                    grace passed                leaving ───────┘
///    └──────────────────── closing ◀──────────────────────────────────────┘
///                             │ pointer back on the rail ──▶ open
///
///   any state ──▶ idle at once: the effect changed, the rail went away or moved, the window closed.
/// ```
///
/// While the machine is anywhere but `idle` a timer reads the real pointer every frame (`tick`) and takes at most one
/// step; nothing else changes the phase. Leaving never depends on an "exited" event, which AppKit doesn't send when a
/// window covers the rail, the rail slides away under a still pointer, or the style changes: the timer sees the pointer
/// outside and the grace runs out. Everything the views draw is derived from the phase.
@MainActor @Observable
final class RailHoverModel {
    enum Phase: Equatable {
        case idle
        /// The pointer is on the rail; the effect opens once it has rested `delay` and the rail has stopped moving.
        case arming(since: ContinuousClock.Instant)
        case open
        /// The pointer is outside the effect; it closes after `leaveGrace` unless the pointer comes back.
        case leaving(since: ContinuousClock.Instant)
        /// Animating back to the rail; the overlay goes once it has settled.
        case closing(since: ContinuousClock.Instant)
    }

    private(set) var phase: Phase = .idle {
        didSet {
            guard phase != oldValue else { return }
            entered(phase, from: oldValue)
        }
    }
    /// The effect this run of the machine is for.
    private(set) var effect: RailHoverEffect?
    /// The rail the pointer came onto: the effects follow only it.
    private(set) var surface: RailSurface?
    /// The rail's frame (window coordinates) when the effect opened; while shown the rail must stay there.
    private(set) var anchor: CGRect?
    /// Magnify: the pointer on the rail (window coordinates), for the icons' growth.
    @ObservationIgnored private(set) var pointer: NSPoint?
    /// Magnify: 0 at rest, 1 grown, animated.
    private(set) var strength: CGFloat = 0
    /// Magnify: the item under the pointer, grown most with its row over the page.
    private(set) var hovered: RailHoveredItem?
    /// Magnify: the items just above and below it, grown a little with smaller rows.
    private(set) var neighbours: [RailHoveredItem] = []
    /// Magnify: the rail's own button under the pointer (the key it reported with `reportButton`), grown in place. It is
    /// read from the pointer like everything else here, never from a button's own hover, which AppKit doesn't end when
    /// a window covers the button or the app goes to the background.
    private(set) var hoveredButton: String? {
        didSet { if hoveredButton != oldValue { syncOverlay() } }
    }
    /// The overlay is on screen (set by its owner). The rail's own items step aside only then, so a failed overlay
    /// cannot leave the rail blank.
    var overlayOnScreen = false

    /// Something is drawn in the overlay: open, leaving or closing.
    var shown: Bool {
        switch phase {
        case .open, .leaving, .closing: true
        case .idle, .arming: false
        }
    }
    /// Expand, Widen: the panel is out (it narrows back while closing).
    var expanded: Bool {
        guard effect?.slidesOut == true else { return false }
        switch phase {
        case .open, .leaving: return true
        default: return false
        }
    }
    /// The wide sidebar in window coordinates, including while it closes. The page's host excludes this area from tracking.
    var widePanelFrame: CGRect? {
        guard shown, effect?.slidesOut == true, let anchor else { return nil }
        return CGRect(x: anchor.minX, y: anchor.minY, width: max(anchor.width, expandWidth()), height: anchor.height)
    }
    /// The overlay's sidebar lies over the rail, so the rail's own items step aside. A wide sidebar covers them only once
    /// it is all the way out (`revealed`): while it fades in, and again as it narrows and fades back, the rail's own tiles
    /// are under it, so tiles and rows hand over to each other instead of swapping in one frame.
    var covered: Bool {
        guard shown, overlayOnScreen else { return false }
        return effect?.slidesOut == true ? revealed : true
    }
    /// Expand, Widen: the panel has finished coming out (`RailHover.reveal`'s length after it opened).
    private(set) var revealed = false
    /// Magnify: the tab row is on screen.
    var rowOnScreen: Bool { effect == .magnify && covered && hovered != nil }
    /// A rail slid in from the window's edge stays while the effects run.
    var holdsSidebar: Bool { phase != .idle }

    // MARK: Wiring

    /// The effect's overlay shows (true) or goes (false).
    @ObservationIgnored var onOverlay: ((Bool) -> Void)?
    /// Magnify's window is prepared while arming. Ordering it in on the first frame made the icons pop.
    @ObservationIgnored var onPrepare: (() -> Void)?
    /// Magnify's window lets the pointer through (true) or takes it where its islands draw (false).
    @ObservationIgnored var onPassThrough: ((Bool) -> Void)?
    @ObservationIgnored private(set) var passingThrough: Bool?
    /// The machine is back at `idle`: a rail slid in from the edge may slide away.
    @ObservationIgnored var onRelease: (() -> Void)?
    /// Something else in the window is in use (an address being typed, a drag, the downloads list): don't close.
    @ObservationIgnored var holdsChrome: () -> Bool = { false }
    /// A tab or group is being dragged. The wide sidebar stays open while a drag goes between it and the page.
    @ObservationIgnored var isDragging: () -> Bool = { false }
    /// A two-finger swipe between Spaces is moving the tiles (`SpaceSwipe`).
    @ObservationIgnored var isSwiping: () -> Bool = { false }
    /// The tab or group is still there: a closed tab's tile stays on screen while it animates out, and Magnify passes over
    /// it to the tile coming into its place.
    @ObservationIgnored var itemExists: (RailItemKind) -> Bool = { _ in true }
    /// Traffic light bounds in window coordinates, where Magnify's window lets clicks through.
    @ObservationIgnored var lightsRect: () -> CGRect? = { nil }
    /// Expand's width when out: the full sidebar's.
    @ObservationIgnored var expandWidth: () -> CGFloat = { RailHover.expandedWidth }
    /// The list of the rail's copy in the overlay, kept scrolled like the rail's (`listScrolled`).
    @ObservationIgnored weak var overlayList: RailSpace?
    @ObservationIgnored private var mirroring = false
    /// Magnify: the hovered row's measured width, for where the pointer may be and to keep the rows beside it shorter.
    var rowWidth: CGFloat = 0
    #if DEBUG
    /// Checks drive the machine with a pretend pointer (window coordinates; nil is off the window).
    @ObservationIgnored var pretendPointer: NSPoint?? {
        didSet { if timer != nil { tick() } }
    }
    var isFastPollingForCheck: Bool { timer != nil && timerInterval < 0.05 }
    #endif

    /// The rail's own buttons (the sidebar button, the foot's controls), in the window's SwiftUI coordinates (from the
    /// top), by who reported them. The overlay always lets the pointer through over them, in every effect: a click there
    /// is for the button, and the overlay window (which the window server routes the pointer to) swallowed it.
    @ObservationIgnored private var buttons: [String: CGRect] = [:]
    func reportButton(_ key: String, frame: CGRect?, label: String? = nil) {
        buttons[key] = frame
        labels[key] = frame == nil ? nil : label
    }
    @ObservationIgnored private var labels: [String: String] = [:]
    /// Magnify: the name of the rail button under the pointer and where it is (window SwiftUI coordinates, from the top),
    /// shown on an island beside it as the tiles show theirs.
    var buttonLabel: (text: String, frame: CGRect)? {
        guard effect == .magnify, let key = hoveredButton, let text = labels[key], let frame = buttons[key] else { return nil }
        return (text, frame)
    }
    /// The key a button that grows under Magnify reports with (`RailButtonGrow`); areas that only let clicks through
    /// (a column of controls) never grow.
    static let growPrefix = "grow-"

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var timerInterval: TimeInterval = 0
    @ObservationIgnored private var moveMonitor: Any?
    @ObservationIgnored private var pendingMoveTick = false
    @ObservationIgnored private var lastTickInstant: ContinuousClock.Instant?
    @ObservationIgnored private var lastPoint: NSPoint?
    @ObservationIgnored private var scrolledSinceTick = false
    @ObservationIgnored private var lastRail: CGRect?
    /// Each item's frame, by the views that drew it (one at a time, but a rebuilt one registers before the last goes).
    @ObservationIgnored private var items: [RailItemKey: [UUID: RailItemEntry]] = [:]

    // MARK: Inputs

    /// A rail's tracking view saw the pointer on it. Starts the machine; on Magnify the icons follow at once.
    func pointerMoved(_ point: NSPoint, rail: RailSurface, effect: RailHoverEffect?) {
        #if DEBUG
        if pretendPointer != nil { return }
        #endif
        guard let effect else { reset(); return }
        if self.effect != effect || surface !== rail {
            reset()
            self.effect = effect
            surface = rail
        }
        start()
        if effect == .magnify, shown { follow(point) }
    }

    /// Back to `idle` at once, nothing shown.
    func reset() {
        phase = .idle
        effect = nil
        hoveredButton = nil
    }

    /// A rail came on screen. Style switches mount the next rail before the last one goes, so the newest is the one to
    /// follow (unless the effects are in use on another).
    func appeared(_ rail: RailSurface) {
        if surface == nil || phase == .idle { surface = rail }
        // Put the overlay window in place ahead of the first hover, once the window is up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.onPrepare?() }
    }

    func disappeared(_ rail: RailSurface) {
        items = items.filter { $0.key.surface != rail.id }
        guard surface === rail else { return }
        reset()
        surface = nil
    }

    /// Called immediately when Space swipe busy state flips so Magnify steps aside or returns without waiting for the heartbeat.
    func swipeStateChanged() {
        guard effect != nil, timer != nil || phase != .idle else { return }
        tick()
    }

    /// The copy of the rail in the overlay mounted: its list starts where the rail's is.
    func adoptOverlayList(_ list: RailSpace) {
        overlayList = list
        DispatchQueue.main.async { [weak self] in Self.scroll(list, like: self?.surface?.list) }
    }

    /// A rail list scrolled: the other one (the rail's, or its copy's in the overlay) follows, so a scroll that lands on
    /// either keeps the icons under each other.
    func listScrolled(_ list: RailSpace) {
        guard !mirroring, shown else { return }
        mirroring = true
        defer { mirroring = false }
        if list === surface?.list { Self.scroll(overlayList, like: list) } else if list === overlayList { Self.scroll(surface?.list, like: list) }
        // The islands move in the same pass as the list, not at the timer's next tick a frame behind it.
        guard effect == .magnify, let pointer, let rail = surface?.windowRect else { return }
        lastScroll = .now
        scrolledSinceTick = true
        follow(pointer, rail: rail)
    }
    /// While the list scrolls, a new item under the pointer takes its island quickly: the hover's glide trailed the list.
    @ObservationIgnored private var lastScroll: ContinuousClock.Instant?
    private var scrolling: Bool { lastScroll.map { .now - $0 < .milliseconds(150) } ?? false }

    #if DEBUG
    /// What Magnify can grow now on the followed rail, top first, with its tile (window coordinates), for checks.
    var growableTilesForCheck: [(kind: RailItemKind, tile: CGRect)] {
        guard let rect = surface?.windowRect else { return [] }
        return visibleItems(rail: rect).map { ($0.key.kind, $0.tile) }
    }
    /// Each registration on the followed rail: whether its view is in a window, and its frame, for checks.
    var registrationsForCheck: [String] {
        items.filter { $0.key.surface == surface?.id }.map { key, owners in
            "\(String(describing: key.kind).prefix(12)):" + owners.values.map { "\($0.space?.view?.window != nil ? "w" : "-")\(Int($0.frame.midY))" }.joined(separator: ",")
        }.sorted()
    }
    /// Every item registered on the followed rail, on screen or scrolled out of the list, for checks.
    var registeredForCheck: Set<RailItemKind> {
        Set(items.keys.filter { $0.surface == surface?.id }.map(\.kind))
    }

    /// Starts the machine as a rail's tracking view would, for checks.
    func startForCheck(rail: RailSurface, effect: RailHoverEffect) {
        if self.effect != effect || surface !== rail { reset(); self.effect = effect; surface = rail }
        // One step, as the pointer's first move takes; the timer takes the next after the views have drawn.
        if timer == nil { start() } else { tick() }
    }
    #endif

    // MARK: Items (Magnify)

    /// `owner` is the view registering: a tile rebuilt registers before the old one goes, and the old one's going must
    /// not take the new one's place with it.
    func register(_ key: RailItemKey, owner: UUID, space: RailSpace, frame: CGRect, iconSize: CGFloat) {
        items[key, default: [:]][owner] = RailItemEntry(space: space, frame: frame, iconSize: iconSize)
    }

    func unregister(_ key: RailItemKey, owner: UUID) {
        items[key]?[owner] = nil
        if items[key]?.isEmpty == true { items[key] = nil }
    }

    /// The items of the rail the effects follow that are on screen (not scrolled out of the list), top first, each as
    /// its 36 pt tile in window coordinates.
    private func visibleItems(rail: CGRect) -> [RailHoveredItem] {
        guard let surface else { return [] }
        var found: [RailHoveredItem] = []
        var clips: [ObjectIdentifier: CGRect] = [:]
        for (key, owners) in items where key.surface == surface.id && itemExists(key.kind) {
            guard let entry = owners.values.first(where: { $0.space?.view?.window != nil }), let space = entry.space, let icon = space.windowRect(entry.frame) else { continue }
            if let scroll = space.view?.enclosingScrollView {
                let id = ObjectIdentifier(scroll)
                let clip = clips[id] ?? {
                    let rect = scroll.convert(scroll.bounds, to: nil)
                    clips[id] = rect
                    return rect
                }()
                guard icon.midY > clip.minY, icon.midY < clip.maxY else { continue }
            }
            let tile = CGRect(x: rail.minX + SidebarRail.tileInset, y: icon.midY - 18, width: 36, height: 36)
            found.append(RailHoveredItem(key: key, tile: tile, iconSize: entry.iconSize))
        }
        return found.sorted { $0.tile.midY > $1.tile.midY }
    }

    /// Magnify's carousel: the tile nearest the pointer (by height alone, so the pointer may be on its row over the
    /// page) and the tiles just above and below it. Sizes change only when that tile changes, never with the pointer
    /// moving within it.
    private func follow(_ point: NSPoint, rail: CGRect? = nil, items list: [RailHoveredItem]? = nil) {
        guard let rail = rail ?? surface?.windowRect else { return }
        if pointer != point { pointer = point }
        let list = list ?? visibleItems(rail: rail)
        guard let index = list.indices.min(by: { abs(list[$0].tile.midY - point.y) < abs(list[$1].tile.midY - point.y) }),
              abs(list[index].tile.midY - point.y) <= 24 else {
            // In a gap on the rail (the line above New Tab, between sections) the carousel stays on its tile: let go
            // there, the islands vanished and the effect closed and opened again as the pointer crossed it.
            if rail.contains(point) { return }
            if hovered != nil { withAnimation(RailHover.glide) { hovered = nil; neighbours = [] } }
            return
        }
        let item = list[index]
        let around = [index - 1, index + 1].filter(list.indices.contains).map { list[$0] }
        guard item != hovered || around != neighbours else { return }
        // The same items moved (the list scrolled under the pointer): the islands go with their tiles at once. A spring
        // there trailed the scroll, a frame's worth more at every frame.
        if item.key == hovered?.key && around.map(\.key) == neighbours.map(\.key) {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                hovered = item
                neighbours = around
            }
        } else {
            withAnimation(scrolling ? .easeOut(duration: 0.1) : RailHover.glide) {
                hovered = item
                neighbours = around
            }
        }
    }

    /// An item's place in the carousel.
    func role(of key: RailItemKey) -> RailMagnifyRole? {
        if hovered?.key == key { return .hovered }
        if neighbours.contains(where: { $0.key == key }) { return .neighbour }
        return nil
    }

    // MARK: The machine

    /// Fast 60 Hz polling is only needed while a timed transition (arming, leaving, closing) or Space swipe is active.
    /// Once settled in `.open` or over a rail button, real pointer/scroll events drive `tick()` directly and a slow
    /// safety heartbeat checks window deactivation or occlusion.
    private var needsFastPolling: Bool {
        switch phase {
        case .arming, .leaving, .closing: true
        case .open, .idle: isSwiping()
        }
    }

    private func start() {
        let wasRunning = timer != nil
        ensureMonitoring()
        if !wasRunning { tick() }
    }

    private func ensureMonitoring() {
        if moveMonitor == nil {
            moveMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .scrollWheel]) { [weak self] event in
                MainActor.assumeIsolated { self?.scheduleMoveTick() }
                return event
            }
        }
        let wanted: TimeInterval = needsFastPolling ? (1.0 / 60) : 0.25
        guard timer == nil || abs(timerInterval - wanted) > 0.001 else { return }
        timer?.invalidate()
        timerInterval = wanted
        let timer = Timer(timeInterval: wanted, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func scheduleMoveTick() {
        let now = ContinuousClock.now
        if lastTickInstant.map({ now - $0 >= .milliseconds(14) }) ?? true {
            pendingMoveTick = false
            tick()
        } else if !pendingMoveTick {
            pendingMoveTick = true
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(16)) { [weak self] in
                guard let self, self.pendingMoveTick else { return }
                self.pendingMoveTick = false
                if self.timer != nil { self.tick() }
            }
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        timerInterval = 0
        if let moveMonitor { NSEvent.removeMonitor(moveMonitor) }
        moveMonitor = nil
        pendingMoveTick = false
        lastRail = nil
        lastPoint = nil
        scrolledSinceTick = false
        hoveredButton = nil
    }

    /// One step: read the pointer and the rail, then move along at most one edge of the graph.
    func tick() {
        lastTickInstant = .now
        guard let effect, let surface, let window = surface.rail.view?.window, let rail = surface.windowRect else {
            reset(); stop(); return
        }
        let point = pointerLocation(in: window)
        let still = lastRail.map { Self.same($0, rail) } ?? false
        lastRail = rail
        // The rail moved or resized while the effect showed over it (slid away, the window resized): let go at once.
        if shown, let anchor, !Self.same(anchor, rail) { reset(); stop(); return }
        let dragging = isDragging()
        let swiping = isSwiping()
        // Fast path while settled in `.open`: skip scanning items and buttons when neither pointer, rail nor scroll moved.
        if phase == .open, still, point == lastPoint, !dragging, !swiping, !scrolledSinceTick {
            ensureMonitoring()
            return
        }
        lastPoint = point
        scrolledSinceTick = false

        let onRail = point.map(rail.contains) ?? false
        // Expand opens from anywhere on the rail: the full sidebar it brings has the same controls as the rail's foot.
        // Magnify's rows never cover the rail's own buttons: over them it lets go at once and lets the click through.
        var under: [String: CGRect] = [:]
        if effect == .magnify, let point { under = buttons(at: point, in: window) }
        let overButtons = !under.isEmpty
        // The smallest button there: a grown button is the one the pointer is on, never the column around it.
        let button = Self.smallestGrower(in: under)
        if hoveredButton != button { hoveredButton = button }
        // Magnify holds only near the tiles: over the rail's empty places (by the lights, below the last tab) it lets go
        // as it does off the rail, rather than staying grown until the pointer leaves the rail.
        let items = effect == .magnify ? visibleItems(rail: rail) : []
        let nearTiles = effect != .magnify || point.map { point in
            items.contains { abs($0.tile.midY - point.y) <= Self.tileReach }
        } == true
        let onTiles = !overButtons && nearTiles && (effect == .magnify || onRail)
        let inZone = !overButtons && ((onRail && nearTiles) || (point.map { zone(rail)?.contains($0) ?? false } ?? false))
        // Magnify steps aside for a drag: its rows and grown icons stayed over the tiles the row moves among, and the
        // rail's own icons stayed hidden under them. So for a swipe between Spaces, which moves every tile.
        if effect == .magnify && (dragging || swiping) {
            if passingThrough != true { passingThrough = true; onPassThrough?(true) }
            if phase != .idle { phase = .idle }
            if hoveredButton != nil { hoveredButton = nil }
            if timer != nil { ensureMonitoring() }
            return
        }
        // A drag that began on the carousel's own tiles is over: its copy of the rail, kept while its list was the drag's
        // source, goes now.
        if phase == .idle, anchor != nil { anchor = nil }
        let overLights = point.map { lightsRect()?.insetBy(dx: -4, dy: -4).contains($0) ?? false } ?? false
        let through = !shown || overLights || overButtons || (dragging && !inZone)
        if through != passingThrough { passingThrough = through; onPassThrough?(through) }
        // The carousel holds still during a drag: its springs on every tile crossed made dragging stutter.
        if effect == .magnify, inZone, let point, shown, !dragging { follow(point, rail: rail, items: items) }
        let now = ContinuousClock.now
        // Expand's sidebar holds still while the window's own controls are in use (an address being typed in it). Magnify
        // has nothing of the kind to keep: its rows go with the pointer, whatever else the window is doing.
        let holds = effect.slidesOut && holdsChrome()

        switch phase {
        case .idle:
            if onRail && onTiles {
                phase = .arming(since: now)
                // Magnify's islands are mounted now, at no strength, so opening fades them in. Chosen in the same update
                // that opens, they were drawn at full strength in one frame (the pop).
                if effect == .magnify, let point { follow(point, rail: rail, items: items) }
            } else if !onRail && hoveredButton == nil && !swiping { stop() }
        case .arming(let since):
            if !onRail || !onTiles { phase = .idle }
            else if still, now - since >= (effect.slidesOut ? RailHover.expandDelay : .zero) {
                anchor = rail
                phase = .open
                if effect == .magnify, let point { follow(point, rail: rail, items: items) }
            }
        case .open:
            if !inZone, !holds { phase = .leaving(since: now) }
        case .leaving(let since):
            if inZone || holds { phase = .open }
            else if now - since >= RailHover.leaveGrace { phase = .closing(since: now) }
        case .closing(let since):
            if onRail, onTiles, still { phase = .open }
            else if now - since >= RailHover.settle { phase = .idle }
        }
        if timer != nil { ensureMonitoring() }
    }

    /// How far from a tile's middle the pointer still counts as on the tiles: past the gaps between sections (the line
    /// above New Tab), short of the rail's empty places.
    private static let tileReach: CGFloat = 32

    private static func isLeaving(_ phase: Phase) -> Bool {
        if case .leaving = phase { true } else { false }
    }

    /// What each phase shows, set once on the way in.
    private func entered(_ new: Phase, from old: Phase) {
        let wasShown = Self.shows(old), isShown = Self.shows(new)
        switch new {
        case .idle:
            // Closed onto one of the rail's buttons (the tiles' effect closes over them): the pointer is still read,
            // or the button's hover and name went with the timer and came back only when the pointer moved. So for a
            // swipe between Spaces: Magnify comes back under the still pointer once it is over.
            if hoveredButton == nil && !isSwiping() { stop() }
            // Nothing stays mounted in the hidden overlay (a whole sidebar, registered for drops); `arming` mounts it
            // again where it will open. Except during a drag: a drag can start on the carousel's tiles, and its list
            // must outlive the drag it is the source of (AppKit still calls it, and the drop moves the rows only when it
            // ends), so the copy stays, unseen and letting the pointer through, until the drag is over (`tick`).
            if !isDragging() { anchor = nil }
            pointer = nil
            hovered = nil
            neighbours = []
            strength = 0
        case .arming:
            onPrepare?()
            // Mount the rail's copy where it will open, so its first frame is whole.
            if let rect = surface?.windowRect { anchor = rect }
        case .open:
            if !wasShown { Self.scroll(overlayList, like: surface?.list) }
            if effect == .magnify { withAnimation(RailHover.grow) { strength = 1 } }
            // Back from `leaving` it never went in.
            if effect?.slidesOut == true, !Self.isLeaving(old) {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: RailHover.revealLength)
                    if let self, self.expanded { self.revealed = true }
                }
            }
        case .leaving:
            break
        case .closing:
            if effect?.slidesOut == true { Self.scroll(surface?.list, like: overlayList) }
            // The carousel keeps its tiles while it fades and shrinks back; they are let go at `idle`.
            if effect == .magnify { withAnimation(RailHover.shrink) { strength = 0 } }
        }
        switch new {
        case .open, .leaving: break
        default: revealed = false
        }
        if wasShown != isShown {
            passingThrough = !isShown
            onPassThrough?(!isShown)
            syncOverlay()
        }
        if new == .idle, old != .idle { onRelease?() }
    }

    /// The overlay window shows while the effects show, or a rail button's name does (the pointer going through it to
    /// the button). It goes a turn after both are over: the rail's own items come back and the copy goes in one update of
    /// the views, which the window server shows as one frame, while the window's alpha reaches it at once, so hidden in
    /// the same turn it left a frame with neither (the rail blinked).
    private func syncOverlay() {
        if shown || buttonLabel != nil {
            onOverlay?(true)
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.shown, self.buttonLabel == nil else { return }
                self.onOverlay?(false)
            }
        }
    }

    private static func smallestGrower(in found: [String: CGRect]) -> String? {
        let growers = found.filter { $0.key.hasPrefix(growPrefix) }
        return growers.min { $0.value.width * $0.value.height < $1.value.width * $1.value.height }?.key
    }

    /// The rail's buttons under a point (window coordinates, from the bottom), by key.
    private func buttons(at point: NSPoint, in window: NSWindow) -> [String: CGRect] {
        let height = window.contentView?.bounds.height ?? 0
        return buttons.filter { CGRect(x: $0.value.minX, y: height - $0.value.maxY, width: $0.value.width, height: $0.value.height).contains(point) }
    }

    /// Where the pointer keeps the effect: Expand's sidebar, or the tab row; both grow from the window's left edge.
    private func zone(_ rail: CGRect) -> CGRect? {
        switch effect {
        case .expand, .widen:
            if let widePanelFrame { return widePanelFrame }
            let base = anchor ?? rail
            return CGRect(x: base.minX, y: base.minY, width: max(base.width, expandWidth()), height: base.height)
        case .magnify:
            // The rows: the hovered one and the smaller ones beside it.
            guard let tile = hovered?.tile else { return nil }
            let rows = neighbours.reduce(tile) { $0.union($1.tile) }
            let width = max(tile.width, rowWidth)
            return CGRect(x: tile.minX, y: rows.minY, width: width, height: rows.height)
        case nil:
            return nil
        }
    }

    /// The pointer in window coordinates, or nil when it is off this window (another window in front, the app inactive).
    private func pointerLocation(in window: NSWindow) -> NSPoint? {
        #if DEBUG
        if let pretend = pretendPointer { return pretend }
        #endif
        guard NSApp.isActive, window.isVisible else { return nil }
        let number = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        guard let front = NSApp.window(withWindowNumber: number), front === window || front.parent === window else { return nil }
        return window.mouseLocationOutsideOfEventStream
    }

    private static func shows(_ phase: Phase) -> Bool {
        switch phase {
        case .open, .leaving, .closing: true
        case .idle, .arming: false
        }
    }

    private static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5 && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5
    }

    /// Scrolls one rail list to where the other is, so Expand's sidebar shows the same rows the rail did.
    private static func scroll(_ target: RailSpace?, like source: RailSpace?) {
        guard let from = source?.view?.enclosingScrollView, let to = target?.view?.enclosingScrollView else { return }
        to.contentView.scroll(to: from.contentView.bounds.origin)
        to.reflectScrolledClipView(to.contentView)
    }
}

/// What a rail item is, for the tab row Magnify shows for it.
enum RailItemKind: Hashable {
    case tab(String)
    case folder(String)
    case newTab
}

struct RailItemKey: Hashable {
    let surface: String
    let kind: RailItemKind
}

enum RailMagnifyRole {
    case hovered
    case neighbour
}

/// The item under the pointer: its 36 pt tile in window coordinates and its icon's size.
struct RailHoveredItem: Equatable {
    let key: RailItemKey
    let tile: CGRect
    let iconSize: CGFloat
}

private struct RailItemEntry {
    weak var space: RailSpace?
    var frame: CGRect
    var iconSize: CGFloat
}
