import Foundation

/// What a window's live folders are doing right now. Runtime only, never saved: the last refresh of each, why one failed,
/// the refreshes under way, and the timer that refreshes them all (`BrowserState+LiveFolders`).
@MainActor @Observable
final class LiveFolderRuntime {
    /// How often every live folder refreshes while Ikago runs.
    static let interval: Duration = .seconds(15 * 60)
    /// A folder shown again by expanding it only refreshes when the last refresh is older than this.
    static let expandAge: TimeInterval = 60

    /// Folder ID → the words for why its last refresh failed. Absent when it worked.
    private(set) var errors: [String: String] = [:]
    /// Folder ID → when it was last refreshed, failed or not.
    private(set) var refreshed: [String: Date] = [:]
    @ObservationIgnored var inFlight: [String: Task<Void, Never>] = [:]
    @ObservationIgnored var timer: Task<Void, Never>?

    func finished(_ id: String, error: String?) {
        inFlight[id] = nil
        errors[id] = error
        refreshed[id] = Date()
    }

    func forget(_ id: String) {
        errors[id] = nil
        refreshed[id] = nil
    }

    /// The tooltip of a live folder: why it failed, else when it was refreshed.
    func help(for id: String) -> String {
        if let error = errors[id] { return "Couldn’t refresh: \(error)" }
        guard let date = refreshed[id] else { return "Live folder" }
        return "Live folder · refreshed " + date.formatted(.relative(presentation: .named))
    }
}
