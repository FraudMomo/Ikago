import Foundation
import WebKit

/// A site's permission request (any kind in `Kinds.catalog`). Fail-closed: `resolve` runs once, and a request
/// that is dropped unresolved (tab closed, window gone) is denied.
@MainActor
final class PermissionRequest {
    struct Kinds: OptionSet, Sendable {
        let rawValue: Int
        static let camera = Kinds(rawValue: 1 << 0)
        static let microphone = Kinds(rawValue: 1 << 1)
        static let notifications = Kinds(rawValue: 1 << 2)
        /// Sharing the screen or a window. Not in the catalog (`PermissionKinds.swift`): it is asked every time and never
        /// saved, so it has no site setting and the site card never lists it.
        static let screen = Kinds(rawValue: 1 << 22)
    }

    enum Decision { case allow, deny }

    let origin: String
    let kinds: Kinds
    private let once: OneShot
    /// Set by `resolve(sharing:)` for a `.screen` request; read by the handler `screenShare` builds.
    private let screenChoice: ScreenChoice?
    var onInvalidated: (() -> Void)?

    init(origin: String, kinds: Kinds, handler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        self.origin = origin
        self.kinds = kinds
        screenChoice = nil
        once = OneShot(handler)
    }

    private init(origin: String, choice: ScreenChoice, handler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        self.origin = origin
        kinds = .screen
        screenChoice = choice
        once = OneShot(handler)
    }

    /// A site's request to share the screen. `answer` gets what the person chose to offer the picker, or nil to deny
    /// (Don't Allow, a closed prompt, a dropped request).
    static func screenShare(origin: String, answer: @escaping @MainActor @Sendable (ScreenShareSource?) -> Void) -> PermissionRequest {
        let choice = ScreenChoice()
        return PermissionRequest(origin: origin, choice: choice) { decision in
            answer(decision == .grant ? choice.source : nil)
        }
    }

    func resolve(_ decision: Decision) { once.fire(decision == .allow ? .grant : .deny) }

    /// Answers a screen request: the picker of this kind opens next.
    func resolve(sharing source: ScreenShareSource) {
        guard let screenChoice else { return resolve(.deny) }
        screenChoice.source = source
        once.fire(.grant)
    }

    func invalidate() {
        resolve(.deny)
        let handler = onInvalidated
        onInvalidated = nil
        handler?()
    }

    deinit {
        let once = once
        Task { @MainActor in once.fire(.deny) }
    }

    static func kinds(for type: WKMediaCaptureType) -> Kinds {
        switch type {
        case .camera: .camera
        case .microphone: .microphone
        case .cameraAndMicrophone: [.camera, .microphone]
        @unknown default: [.camera, .microphone]
        }
    }
}

@MainActor private final class ScreenChoice { var source: ScreenShareSource? }

/// Holds WebKit's decision handler and calls it at most once (WebKit requires exactly once).
private final class OneShot: @unchecked Sendable {
    private var handler: (@MainActor @Sendable (WKPermissionDecision) -> Void)?

    init(_ handler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) { self.handler = handler }

    @MainActor func fire(_ decision: WKPermissionDecision) {
        guard let handler else { return }
        self.handler = nil
        handler(decision)
    }
}
