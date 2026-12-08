import AppKit
import SwiftUI

/// The icon sidebar's hover effects (Settings ▸ Layout ▸ Sidebar ▸ Icon sidebar on hover).
///
/// - Magnify: the icons near the pointer grow in place, like the Dock (`RailMagnifyIcon`), each on a frosted island over
///   the page with its name, the most frost for the item under the pointer (`RailMagnifyLayer`).
/// - Expand: the full sidebar opens over the rail and the page, laid out exactly as when it is always shown, with its
///   controls, address field, essentials, groups and drags (`RailExpandPanel`).
///
/// Both draw over the page in a window of their own (`RailOverlay`): AppKit sends pointer moves to every tracking area
/// under the pointer whatever covers it, so the page under them went on hovering; the window server sends the pointer
/// to the overlay only where it draws. When they open and close is `RailHoverModel`'s state machine, and nothing else.
/// Off by default, and off under Reduce Motion.
enum RailHover {
    /// Expand's width when the full sidebar's isn't known.
    static let expandedWidth: CGFloat = 240
    /// The icon under the pointer at its largest (a 16 pt icon grows to about 18 pt, inside its 36 pt tile), and the
    /// ones just above and below it: a restrained peak that barely touches its neighbours. Names never grow.
    static let largest: CGFloat = 1.15
    static let neighbour: CGFloat = 1.05
    /// A rail button growing in place under the pointer.
    static let buttonScale: CGFloat = 1.08
    /// The carousel moving from tile to tile: the icons growing and shrinking and the islands gliding, on the app's own
    /// quick spring (`Animation.ikago`).
    static let glide = Animation.ikago
    /// Magnify easing in as the pointer arrives, and out as it leaves.
    static let grow = Animation.easeOut(duration: 0.15)
    static let shrink = Animation.easeInOut(duration: 0.16)
    /// Expand opening: a decelerating curve (fast start, soft landing), as Chrome-style vertical tabs widen.
    static let reveal = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.17)
    static let revealLength = Duration.milliseconds(170)
    static let conceal = Animation.timingCurve(0.3, 0, 0.8, 0.15, duration: 0.12)
    /// Show Names fading onto the rail's own tiles as it closes: eased out over the whole close, so the handover is
    /// seen. On `conceal`'s slow start it all happened in the last few frames and read as a pop.
    static let handover = Animation.easeOut(duration: 0.16)
    /// How far Expand's sidebar slides in from as it comes out.
    static let slide: CGFloat = 24
    /// How long the effects take to settle back onto the rail, after which the overlay goes.
    static let settle: Duration = .milliseconds(180)
    /// How long the pointer rests on the rail before it widens, so crossing it to the window's edge doesn't flash it.
    static let expandDelay: Duration = .milliseconds(50)
    /// How long the effects stay after the pointer leaves them, to forgive a slip.
    static let leaveGrace: Duration = .milliseconds(120)

    /// An icon's scale for its place in Magnify's carousel, at `strength` (0 at rest, 1 grown).
    static func scale(_ role: RailMagnifyRole?, strength: CGFloat) -> CGFloat {
        let full: CGFloat = switch role {
        case .hovered: largest
        case .neighbour: neighbour
        case nil: 1
        }
        return 1 + (full - 1) * strength
    }

    /// The island behind an item (its row over the page): never shorter than the item's 36 pt tile, so the tile under it
    /// never shows above or below, and around a large grown icon the same room on every side.
    static let islandInset: CGFloat = 6
    static func islandHeight(iconSize: CGFloat, scale: CGFloat) -> CGFloat { max(36, iconSize * scale + 2 * islandInset) }
    /// The name's size: the sidebar's own, at every scale.
    static let nameSize: CGFloat = 13
    /// How much frost an island has: the most for the item under the pointer, less as the icon is less grown.
    static func frost(scale: CGFloat) -> Double {
        let grown = max(0, min(1, Double((scale - 1) / (largest - 1))))
        return grown == 0 ? 0 : 0.25 + 0.75 * grown
    }
}

/// One host's coordinate space in a rail: the rail itself, and its list, which scrolls in its own `NSHostingView`.
/// Views inside measure their frames in it with SwiftUI's layout and the space's anchor view turns those into window
/// coordinates live, scroll included.
@MainActor
final class RailSpace {
    let name: String
    weak var view: NSView?
    weak var surface: RailSurface?
    init(_ name: String) { self.name = name }

    /// `local` in window coordinates (AppKit's, from the bottom).
    func windowRect(_ local: CGRect) -> CGRect? {
        guard let view, view.window != nil else { return nil }
        return view.convert(local, to: nil)
    }
}

/// One rail on screen: the docked one, or one slid in from the window's edge, with its spaces.
@MainActor
final class RailSurface {
    let rail = RailSpace("rail")
    let list = RailSpace("rail.list")
    /// Names this rail's tracking view among the places the pointer can be.
    let id = UUID().uuidString
    init() {
        rail.surface = self
        list.surface = self
    }

    var isOnScreen: Bool { rail.view?.window != nil }

    /// The rail's frame in window coordinates (AppKit's).
    var windowRect: CGRect? {
        guard let view = rail.view, view.window != nil else { return nil }
        return view.convert(view.bounds, to: nil)
    }
}

// MARK: - Magnify

private struct RailHoverModelKey: EnvironmentKey { static let defaultValue: RailHoverModel? = nil }
private struct RailSpaceKey: EnvironmentKey { static let defaultValue: RailSpace? = nil }
private struct RailItemsHiddenKey: EnvironmentKey { static let defaultValue = false }
private struct RailCopyKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Set while Magnify is on: the rail's icons grow near the pointer.
    var railHover: RailHoverModel? {
        get { self[RailHoverModelKey.self] }
        set { self[RailHoverModelKey.self] = newValue }
    }
    var railSpace: RailSpace? {
        get { self[RailSpaceKey.self] }
        set { self[RailSpaceKey.self] = newValue }
    }
    /// Inside Magnify's copy of the rail in the overlay (`SidebarRail.magnified`).
    var railCopy: Bool {
        get { self[RailCopyKey.self] }
        set { self[RailCopyKey.self] = newValue }
    }
    /// Inside a shut group: its tiles are mounted but not on screen, so the pointer is never on them.
    var railItemsHidden: Bool {
        get { self[RailItemsHiddenKey.self] }
        set { self[RailItemsHiddenKey.self] = newValue }
    }
}

extension View {
    /// Makes this view a rail coordinate space: icons inside measure themselves against it.
    func railSpace(_ space: RailSpace, onScroll: (() -> Void)? = nil) -> some View {
        coordinateSpace(.named(space.name))
            .background(RailSpaceAnchor(space: space, onScroll: onScroll))
            .environment(\.railSpace, space)
    }
}

/// A rail icon under Magnify. `icon` draws it at the size it is given: the rail's own icon at `iconSize`, the copy's in the
/// overlay at the size its place in the carousel grows it to. It is laid out at that size, never scaled afterwards: a
/// scaled bitmap is blurry, an icon drawn at its size is as sharp as one at rest. The tile around it (36 pt) never
/// changes, so the tiles and the pointer's measure of them stay put. The copy in the overlay shows while Magnify shows;
/// the rail's own steps aside.
struct RailMagnifyIcon<Icon: View>: View {
    let kind: RailItemKind
    let iconSize: CGFloat
    @ViewBuilder let icon: (CGFloat) -> Icon
    @Environment(\.railHover) private var model
    @Environment(\.railSpace) private var space
    @Environment(\.railItemsHidden) private var hidden
    @Environment(\.railCopy) private var copy
    @State private var frame: CGRect = .zero
    @State private var owner = UUID()

    var body: some View {
        if let model, let space, let surface = space.surface {
            // The copy in the overlay grows the icons of the rail it copies, which is the one the pointer is measured
            // against; only that rail's icons register.
            let followed = copy ? model.surface ?? surface : surface
            let key = RailItemKey(surface: followed.id, kind: kind)
            let scale = copy ? RailHover.scale(model.role(of: key), strength: model.strength) : 1
            icon(iconSize * scale)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space.name)) } action: { new in
                    frame = new
                    if !copy, !hidden { model.register(key, owner: owner, space: space, frame: new, iconSize: iconSize) }
                }
                .onChange(of: hidden, initial: true) { _, now in
                    guard !copy else { return }
                    if now { model.unregister(key, owner: owner) } else { model.register(key, owner: owner, space: space, frame: frame, iconSize: iconSize) }
                }
                .onDisappear { if !copy { model.unregister(key, owner: owner) } }
                .animation(RailHover.glide, value: scale)
                // The rail's own icon steps aside for as long as the copy's lies over it, and comes back in the same update
                // that takes the copy away (`RailHoverModel.entered`). Faded in under the copy while it shrank back, both
                // drew at once and the icons brightened for a moment. Not 0, or SwiftUI stops hit-testing.
                .opacity(!copy && model.covered && model.surface === surface ? 0.001 : 1)
                // At once, never with the tile's own fade around it (`RailTileChrome`): faded in after the overlay had
                // gone, the icons vanished for a moment and came back.
                .animation(nil, value: model.covered)
        } else {
            icon(iconSize)
        }
    }
}

extension View {
    /// A rail tile's own chrome (its glass, its tint, the active highlight) steps aside while Magnify's island is over it:
    /// seen through the island's frost it was a second outline around it.
    func railTileChrome(_ kind: RailItemKind) -> some View { modifier(RailTileChrome(kinds: [kind])) }
    func railTileChrome(_ kinds: [RailItemKind]) -> some View { modifier(RailTileChrome(kinds: kinds)) }
}

private struct RailTileChrome: ViewModifier {
    let kinds: [RailItemKind]
    @Environment(\.railHover) private var model
    @Environment(\.railSpace) private var space
    @Environment(\.railCopy) private var copy

    func body(content: Content) -> some View {
        if let model, let space, let surface = space.surface, !copy {
            let covered = model.covered && model.surface === surface
                && kinds.contains { model.role(of: RailItemKey(surface: surface.id, kind: $0)) != nil }
            // Not 0: SwiftUI stops hit-testing a view it no longer draws.
            content.opacity(covered ? max(0.001, 1 - model.strength) : 1).animation(RailHover.glide, value: covered)
        } else {
            content
        }
    }
}

/// The view a `RailSpace` converts through. It fills the space's view exactly, flipped like SwiftUI, and reports when
/// the list scrolls (the clip view's bounds move, the icons' own frames don't).
private struct RailSpaceAnchor: NSViewRepresentable {
    let space: RailSpace
    let onScroll: (() -> Void)?

    func makeNSView(context: Context) -> AnchorView { AnchorView() }
    func updateNSView(_ view: AnchorView, context: Context) {
        view.space = space
        // A rebuilt list keeps each row's space for the row's new cell, while the old cell, out of the window, can still
        // update: only a view in a window (or the first one) is the space's, or Magnify measured the row against a view
        // that wasn't on screen and skipped its tile.
        if view.window != nil || space.view?.window == nil { space.view = view }
        view.onScroll = onScroll
    }

    final class AnchorView: NSView {
        weak var space: RailSpace?
        var onScroll: (() -> Void)?
        private var observer: NSObjectProtocol?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observer.map(NotificationCenter.default.removeObserver)
            observer = nil
            if window != nil { space?.view = self }
            guard window != nil, let clip = enclosingScrollView?.contentView else { return }
            clip.postsBoundsChangedNotifications = true
            observer = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onScroll?() }
            }
        }
    }
}

// MARK: - Tracking

/// Follows the pointer over a view, in window coordinates (nil when it leaves). AppKit's tracking area: SwiftUI's hover
/// misses moves across hosts and a pointer arriving fast. The rail's effects use it only to start
/// (`RailHoverModel.pointerMoved`); their state machine reads the pointer itself from then on.
struct RailPointerTracker: FillingViewRepresentable {
    let onMove: (NSPoint?) -> Void
    func makeNSView(context: Context) -> RailTrackingView { RailTrackingView() }
    func updateNSView(_ view: RailTrackingView, context: Context) { view.onMove = onMove }
}

/// Tracks in any window of the active app, checks every report against where the view is now, and catches up with a
/// pointer already inside when the view arrives, changes size or its window comes forward, none of which AppKit
/// reports as an entry. Anything that changes under a still pointer (the view arriving, the window coming forward,
/// resizing or moving) holds it back from opening anything until the pointer moves (`stillAt`).
final class RailTrackingView: NSView {
    var onMove: (NSPoint?) -> Void = { _ in }
    private var isInside = false
    /// Where the pointer was (screen) when the app or window came forward or this view arrived under it (a sidebar
    /// change puts a rail or an edge under a still pointer): nothing opens until the person moves the pointer from there.
    /// Without it the icon sidebar's Expand and the hidden sidebar opened by themselves after ⌘Tab or a click on the
    /// sidebar button.
    private var stillAt: NSPoint?
    private var observers: [NSObjectProtocol] = []

    #if DEBUG
    /// Checks put the pointer here (screen coordinates), with the app counted as active and the window in front; nil is
    /// the real pointer.
    nonisolated(unsafe) static var pretendScreenPointer: NSPoint?
    #endif

    /// Where the pointer is on screen.
    private var pointerOnScreen: NSPoint {
        #if DEBUG
        if let pretend = Self.pretendScreenPointer { return pretend }
        #endif
        return NSEvent.mouseLocation
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
        syncSoon()
    }

    override func mouseEntered(with event: NSEvent) { moved(event.locationInWindow) }
    override func mouseMoved(with event: NSEvent) { moved(event.locationInWindow) }

    /// A move the person made: ignored while the pointer is still where it was when things changed under it.
    private func moved(_ point: NSPoint) {
        if let still = stillAt {
            let now = pointerOnScreen
            guard hypot(now.x - still.x, now.y - still.y) >= 3 else { return }
            stillAt = nil
        }
        follow(point)
    }

    /// Something changed under a pointer that may not have moved: wait for it to move before opening anything.
    private func holdStill() { stillAt = pointerOnScreen }
    override func mouseExited(with event: NSEvent) { leave() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Leaving its window (always before it goes away) removes them.
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let window else { leave(); return }
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] {
            observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.holdStill(); self?.sync() }
            })
        }
        // The window changed under a pointer that didn't move (a resize drags the edge strip along with the pointer, a
        // tiling move puts it under one): nothing opens until the person moves from there.
        for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didMoveNotification] {
            observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.holdStill() }
            })
        }
        observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.leave() }
        })
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.holdStill(); self?.sync() }
        })
        holdStill()
        syncSoon()
    }

    private func syncSoon() {
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.sync() } }
    }

    /// Whether the pointer is over this view now, in this window and not under another window in front of it.
    private func sync() {
        guard let window, isAppActive, !isHiddenOrHasHiddenAncestor else { leave(); return }
        let screen = pointerOnScreen
        let point = window.convertPoint(fromScreen: screen)
        let frontmost = isPretending || NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0) == window.windowNumber
        // Catching up only keeps something already open; it never opens it (`stillAt`).
        if frontmost && contains(point) { if isInside || stillAt == nil { report(point) } } else { leave() }
    }

    private var isAppActive: Bool { isPretending || NSApp.isActive }

    private var isPretending: Bool {
        #if DEBUG
        return Self.pretendScreenPointer != nil
        #else
        return false
        #endif
    }

    /// Within the view's own bounds (and not clipped). `visibleRect` alone can reach past them: a 10 pt edge strip counted
    /// the whole window, so every catch-up (a resize) found the pointer "on the edge".
    private func contains(_ windowPoint: NSPoint) -> Bool {
        visibleRect.intersection(bounds).contains(convert(windowPoint, from: nil))
    }

    private func follow(_ point: NSPoint) {
        if contains(point) { report(point) } else { leave() }
    }

    private func report(_ point: NSPoint) {
        isInside = true
        onMove(point)
    }

    #if DEBUG
    /// What AppKit's tracking reports when the person moves the pointer to `screen` (a move or an exit).
    func simulatePointer(at screen: NSPoint) {
        Self.pretendScreenPointer = screen
        let point = window?.convertPoint(fromScreen: screen) ?? .zero
        if contains(point) { moved(point) } else { leave() }
    }
    #endif

    private func leave() {
        guard isInside else { return }
        isInside = false
        onMove(nil)
    }
}
