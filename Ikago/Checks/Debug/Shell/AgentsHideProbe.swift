#if DEBUG
import Observation

/// The driver's `agentshover` step shows the Agents group's hide button without a pointer, for window shots
/// (`AgentsHideButton.shows`).
@MainActor @Observable
final class AgentsHideProbe {
    static let shared = AgentsHideProbe()
    var isForced = false
    static var forced: Bool { shared.isForced }
}
#endif
