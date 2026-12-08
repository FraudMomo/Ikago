import Foundation

/// The clock of watched tabs: each one's loop sleeps its interval, then asks its page to check (`checkWatchedPage`).
/// Follows the model: a tab gaining, losing or changing its watch starts, stops or restarts its loop.
@MainActor
final class TabWatcher {
    private weak var content: WebContentViewController?
    private var loops: [String: (interval: WatchInterval, task: Task<Void, Never>)] = [:]

    init(content: WebContentViewController) { self.content = content }

    deinit { loops.values.forEach { $0.task.cancel() } }

    func stop() {
        loops.values.forEach { $0.task.cancel() }
        loops.removeAll()
    }

    /// Brings the loops in line with the tabs. A watch that just began reads its page at once, so the first check has
    /// something to compare with. Private windows watch nothing.
    func sync() {
        guard let content else { return }
        var watched: [String: WatchInterval] = [:]
        if !content.state.isPrivate { for tab in content.state.tabs { watched[tab.id] = tab.watch } }
        for (id, loop) in loops where watched[id] != loop.interval {
            loop.task.cancel()
            loops[id] = nil
        }
        for (id, interval) in watched where loops[id] == nil {
            loops[id] = (interval, Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(interval.rawValue), tolerance: .seconds(interval.rawValue / 10))
                    guard !Task.isCancelled else { return }
                    self?.content?.controller(for: id)?.checkWatchedPage()
                }
            })
            content.controller(for: id)?.readWatchedPage()
        }
    }
}
