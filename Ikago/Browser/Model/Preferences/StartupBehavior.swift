import Foundation

/// What a launch shows (Settings ▸ On Startup). Every choice but a fresh start keeps the saved tabs: the new tab and the
/// chosen pages open in front of them, and the tabs left behind wait unloaded in the sidebar.
enum StartupBehavior: String, Codable, CaseIterable, Identifiable {
    /// The tab that was open when Ikago quit. The default.
    case continueSession
    /// A new tab, as ⌘T opens one.
    case newTab
    /// A new tab, every tab but the pinned ones closed.
    case freshStart
    /// The pages in `BrowserPreferences.startupPages`.
    case pages

    var id: String { rawValue }

    /// A saved choice this version doesn't know reads as Continue, so it never fails the session.
    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .continueSession
    }

    var name: String {
        switch self {
        case .continueSession: "Continue where you left off"
        case .newTab: "Open a new tab"
        case .freshStart: "Start fresh"
        case .pages: "Open specific pages"
        }
    }

    var detail: String {
        switch self {
        case .continueSession: "Shows the tab you were on last time."
        case .newTab: "Your other tabs stay in the sidebar."
        case .freshStart: "Opens a new tab and closes all others. Pinned tabs stay."
        case .pages: "Opens the pages you choose."
        }
    }

    /// The most pages a launch opens, however many are saved.
    static let pageLimit = 20
}
