import Foundation

/// A Space: its own tabs, pinned tabs, folders and theme. An isolated Space also gets its
/// own WebKit data store (separate logins and cookies, see WebProfiles).
struct SpaceProfile: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var symbol: String
    /// Isolated Spaces use their own data store; shared ones use the Default profile.
    var isolated: Bool
    /// Window color in light and dark mode; nil uses the standard color.
    var colors: SpaceColors?
    /// Pre-color-picker sessions stored a theme name; read once to seed `colors`.
    var theme: String?

    /// The sidebar hides this Space's groups, to show only its tabs: Hide Groups over the groups, until Show Groups.
    /// Optional so older sessions restore with their groups shown.
    var hidesGroups: Bool? = nil

    /// The icon sidebar hides this Space's pinned tabs, to show only its other tabs, until they are shown again or one is
    /// chosen. Optional so older sessions restore with their pins shown.
    var railHidesPins: Bool? = nil

    /// The engine this Space's pages open in, after the person's per-site rules (`SiteEngines`); nil follows Ikago's
    /// default engine. Optional so older sessions restore, still following the default.
    var engine: BrowserEngine? = nil

    var resolvedColors: SpaceColors { colors ?? SpaceColors.legacy(theme) ?? .standard }

    /// Profile ID handed to WebProfiles: "Default" or the Space's UUID string.
    var profileID: String { isolated ? id.uuidString : "Default" }

    static let defaultSpace = SpaceProfile(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
        name: "Personal",
        symbol: "house",
        isolated: false
    )
}

/// A collapsible group of tabs in one Space's sidebar.
struct TabFolder: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var spaceID: UUID
    var isOpen = true
    /// Label color: a `FolderTag` name, or "#RRGGBB" for a color of the person's own; nil is plain.
    var tag: String? = nil
    /// Closed by the retired Top Bar's "Close Group": its pages stay unloaded until reopened (Tab ▸ Reopen Closed
    /// Group). Optional so older sessions restore; the sidebar still lists it.
    var isClosed: Bool? = nil
    /// The group's icon: an SF Symbol name or an emoji. Nil is a folder in the group's color.
    var icon: String? = nil
    /// The group this one sits inside (nested groups); nil, or a group that no longer exists, is top level.
    var parentID: String? = nil
    /// Where a top-level group sits: nil in the block above the tabs (above the New Tab line); "" first among the loose
    /// tabs; a tab's id right after that loose tab, as Chrome and Firefox place groups among tabs. Optional so older
    /// sessions restore into the block, as before.
    var afterTabID: String? = nil
    /// What the group is for when it isn't a plain one (the Agents group, `agentsFolderID`). Optional so older sessions
    /// restore; nil is every group made by hand.
    var role: FolderRole? = nil
    /// The person hid this group but wants what runs in it to keep running (Hide Agents Group): `isClosed` with its tabs
    /// awake, and agents still driving them. Showing the group clears it. Nil is a group hidden the usual way (its tabs
    /// asleep), and every group of an older session. Optional so older sessions restore.
    var runsHidden: Bool? = nil
    /// Set on a live folder: the source that fills it with items (`LiveSource`). Nil is a plain group, and every group of
    /// an older session. Optional so older sessions restore.
    var live: LiveSource? = nil
}

/// A group Ikago itself keeps for a purpose.
enum FolderRole: String, Codable {
    /// The group agents' tabs open in.
    case agents
}

/// Colors a folder can be labeled with, like tags.
enum FolderTag: String, CaseIterable, Identifiable {
    case red, orange, yellow, green, teal, blue, purple, pink, gray
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
}
