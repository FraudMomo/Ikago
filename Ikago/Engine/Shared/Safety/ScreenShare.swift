import Foundation

/// What a site that asked to share the screen (`getDisplayMedia`) may share: the person's answer to the prompt.
/// macOS's own sharing picker then lists that kind, and the page gets only what is picked there.
enum ScreenShareSource: Sendable {
    case screen, window

    /// What WebKit's private display-capture delegate expects (`WKDisplayCapturePermissionDecision`):
    /// Deny 0, ScreenPrompt 1, WindowPrompt 2. A missing answer denies.
    static func webKitDecision(_ source: ScreenShareSource?) -> Int {
        switch source {
        case nil: 0
        case .screen?: 1
        case .window?: 2
        }
    }
}

/// The buttons of the screen-sharing prompt, in order (`PermissionPrompt`).
enum ScreenShareText {
    static let window = "Share Window…"
    static let screen = "Share Screen…"
    static let decline = "Don’t Allow"
    static func title(host: String) -> String { "Share your screen with \(host)?" }
}
