import Foundation

/// Where the Chats section sits among the sidebar's sections, saved as `BrowserPreferences.chatsPosition` (unset: below
/// Essentials). In the sidebar's list the sections run: pinned rows above Essentials, Essentials, the pinned block, the
/// New Tab line, the tabs.
enum ChatsPosition: String, Codable, CaseIterable {
    /// Above everything, Essentials too.
    case top
    /// Right under Essentials, above the pinned rows and groups.
    case belowEssentials
    /// Under the pinned block, above the New Tab line and the tabs.
    case aboveTabs
    /// After the last tab.
    case bottom

    /// A saved position this version doesn't know reads as the default, so it never fails the session.
    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .belowEssentials
    }

    /// The next position up or down the sidebar (nil at the ends).
    func moved(by step: Int) -> ChatsPosition? {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self), all.indices.contains(index + step) else { return nil }
        return all[index + step]
    }
}
