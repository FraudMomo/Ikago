#if DEBUG
import Observation

/// The driver's `agentshover` step shows the Agents group's hide button without a pointer, and `groupsbarhover` the
/// groups' bar's buttons, for window shots (`AgentsHideButton.shows`, `SidebarGroupsBar`).
@MainActor @Observable
final class AgentsHideProbe {
    static let shared = AgentsHideProbe()
    var isForced = false
    var isBarForced = false
    /// The groups' New Tab in Group plus (`groupplus`).
    var isGroupPlusForced = false
    static var forced: Bool { shared.isForced }
}
#endif
