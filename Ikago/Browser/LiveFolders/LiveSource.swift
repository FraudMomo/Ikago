import Foundation

/// Where a live folder's items come from. Saved on the folder (`TabFolder.live`), which is why the folder's field is
/// optional: a folder of an older session has none and stays a plain one.
struct LiveSource: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case feed
        case githubAuthored, githubReviews, githubAssigned

        var isGitHub: Bool { self != .feed }

        /// What the GitHub choices are called in the sheet.
        var title: String {
            switch self {
            case .feed: "Feed or site"
            case .githubAuthored: "Pull requests I opened"
            case .githubReviews: "Review requests for me"
            case .githubAssigned: "Issues assigned to me"
            }
        }

        /// What an unnamed folder of this source is called.
        var folderName: String {
            switch self {
            case .feed: "Feed"
            case .githubAuthored: "My Pull Requests"
            case .githubReviews: "Review Requests"
            case .githubAssigned: "Assigned Issues"
            }
        }
    }

    var kind: Kind
    /// A feed's or site's address, or a GitHub user name.
    var target: String
    /// The items brought in so far, newest first and bounded: a closed or taken-out item is not brought back, and what is
    /// not in it is new. Optional so a source without any yet saves little.
    var seen: [String]? = nil

    static let maxItems = 25
    static let maxSeen = 400
    static let maxLength = 2048

    /// The source as a damaged or hostile session could hold it: nil when it can't be used, `seen` cut to its bound.
    var checked: LiveSource? {
        guard !target.isEmpty, target.utf8.count <= Self.maxLength else { return nil }
        var source = self
        source.seen = seen.map { Array($0.filter { $0.utf8.count <= Self.maxLength }.prefix(Self.maxSeen)) }
        return source
    }

    /// A feed address as typed: "example.com/feed" gets https://, anything that isn't a web address is nil.
    static func feedAddress(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= maxLength, !text.contains(where: \.isWhitespace) else { return nil }
        let address = text.contains("://") ? text : "https://" + text
        return AddressResolver.isWebURL(address) ? address : nil
    }

    /// A GitHub user name as typed (an "@" in front is dropped): letters, digits and hyphens, at most 39.
    static func gitHubUser(_ text: String) -> String? {
        var name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.hasPrefix("@") { name.removeFirst() }
        guard (1...39).contains(name.count), name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return nil }
        return name
    }

    /// The source for what the person typed, or nil while it isn't usable.
    static func make(_ kind: Kind, typed: String) -> LiveSource? {
        (kind.isGitHub ? gitHubUser(typed) : feedAddress(typed)).map { LiveSource(kind: kind, target: $0) }
    }
}

/// What marks a tab as one of a live folder's items. Saved with the tab (optional there, so older sessions restore).
struct LiveItemMark: Codable, Equatable {
    /// The item's id in its source (its link, or its feed id), to match it on the next refresh.
    var id: String
    /// Not looked at yet: the tab shows a dot until it is chosen.
    var unread: Bool? = nil
    /// Opened by the person, so it stays when the source drops it. (Taking a tab out of its folder ends the mark.)
    var kept: Bool? = nil

    var checked: LiveItemMark? { id.utf8.count <= LiveSource.maxLength ? self : nil }
}

/// One entry of a source, as read from a feed or GitHub: outside data, already bounded.
struct LiveItem: Equatable, Sendable {
    var id: String
    var title: String
    var url: String
    var date: Date?

    static let maxTitle = 200
}
