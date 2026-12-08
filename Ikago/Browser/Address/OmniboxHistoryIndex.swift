import Foundation

/// The part of history the address bar ranks on each keystroke: the most recent pages, plus older ones typed or visited
/// often, newest first. History holds up to `HistoryStore.maxVisits`; scanning all of it per key would make typing
/// slow, and pages outside this slice rank too low to show anyway. Rebuilt only when history changes, with each page's
/// text already in the forms the ranking compares.
@MainActor
final class OmniboxHistoryIndex {
    static let recent = 5_000, frequent = 5_000
    private var generation: Int?
    /// Pages (not search results), newest first.
    private(set) var visits: [Visit] = []
    /// Earlier searches, newest first.
    private(set) var searches: [(terms: String, visit: Visit)] = []
    /// `visits` merged per page (`OmniboxURL.key`).
    private(set) var pages: [String: OmniboxPage] = [:]

    func update(_ state: BrowserState) {
        guard generation != state.historyGeneration else { return }
        generation = state.historyGeneration
        visits = []; searches = []; pages = [:]
        var extra = 0
        for (index, visit) in state.history.enumerated() {
            if index >= Self.recent {
                guard extra < Self.frequent, (visit.typed ?? 0) > 0 || (visit.visits ?? 1) >= 4 else { continue }
                extra += 1
            }
            if let terms = OmniboxURL.searchTerms(visit.url) { searches.append((terms, visit)); continue }
            visits.append(visit)
            let key = OmniboxURL.key(visit.url)
            var page = pages[key] ?? OmniboxPage(url: visit.url, title: visit.title)
            page.inHistory = true
            page.visits += visit.visits ?? 1; page.typed += visit.typed ?? 0; page.time = max(page.time, visit.time)
            pages[key] = page
        }
        for key in pages.keys { pages[key]!.text = OmniboxText(title: pages[key]!.title, url: pages[key]!.url) }
    }
}

/// One page in the address bar's ranking: its history, whether it is bookmarked, and an open tab showing it.
struct OmniboxPage {
    var url: String, title: String, visits = 0, typed = 0, time: UInt64 = 0
    var bookmarked = false, inHistory = false, tabID: String?
    /// `title` and `url` ready for `OmniboxScore.topicality`; nil once the title changes.
    var text: OmniboxText?
    var frecency: Double {
        let base = inHistory ? OmniboxScore.frecency(visits: visits, typed: typed, time: time) : 0.4
        return min(1, base + (bookmarked ? 0.2 : 0))
    }
    /// Pages typed, visited repeatedly or bookmarked inline-autocomplete all the way (as in Chromium).
    var inlineable: Bool { typed > 0 || visits >= 3 || bookmarked }
    /// Any site you've been to or have open completes to its host ("tel" → telnyx.com).
    var hostInlineable: Bool { inlineable || visits >= 1 || tabID != nil }
}
