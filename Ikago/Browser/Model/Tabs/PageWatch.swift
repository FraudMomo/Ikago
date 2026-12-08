import CryptoKit
import Foundation

/// How often a watched tab is reloaded in the background to see whether its page changed.
enum WatchInterval: Int {
    case fiveMinutes = 300, fifteenMinutes = 900, hour = 3600, day = 86_400
#if DEBUG
    /// Checks only: quick enough to see a change within a run. Never offered, and a saved 3 means nothing in a release.
    case testing = 3
#endif

    /// What the Watch for Changes menu offers.
    static let offered: [WatchInterval] = [.fiveMinutes, .fifteenMinutes, .hour, .day]

    /// A saved value, or nil for one this build doesn't know (a session is outside data).
    init?(saved: Int?) {
        guard let saved, let interval = Self(rawValue: saved) else { return nil }
        self = interval
    }

    var title: String {
        switch self {
        case .fiveMinutes: "Every 5 Minutes"
        case .fifteenMinutes: "Every 15 Minutes"
        case .hour: "Every Hour"
        case .day: "Every Day"
#if DEBUG
        case .testing: "Every 3 Seconds"
#endif
        }
    }
}

/// Reading a watched page: its visible text, reduced to a fingerprint that ignores spacing.
enum PageWatch {
    /// The most of a page's text that is read.
    static let textLimit = 200_000
    /// The page's visible text, as a script body for the engine's isolated world (`WebTab.callAsync`).
    static let textScript = "return document.body ? document.body.innerText.slice(0, \(textLimit)) : ''"

    /// A fingerprint of `text` with its whitespace collapsed, so a re-flowed page isn't a change.
    static func digest(_ text: String) -> String {
        let collapsed = text.prefix(textLimit).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return SHA256.hash(data: Data(collapsed.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
