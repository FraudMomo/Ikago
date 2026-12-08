import Foundation

/// One omnibox result. Relevance follows Chromium's scale: inline-autocompleted navigation
/// (1400+) beats search-what-you-typed (1300), which beats previous and suggested searches
/// (1200s) and ordinary history/bookmark matches (≤ 1199).
struct OmniboxMatch: Identifiable, Equatable {
    enum Kind: Hashable { case open(String), search(String) }
    enum Source: Equatable { case whatYouTyped, history, bookmark, openTab, searchHistory, suggestion, action }

    var id: Kind { kind }
    let kind: Kind
    let source: Source
    /// Search rows: the query. Navigation rows: the page title (or its address).
    let title: String
    /// Search rows: "Search Google" for what-you-typed. Navigation rows: the address without scheme.
    let subtitle: String
    /// Text the field shows while this row is highlighted with the arrow keys.
    let fill: String
    var relevance: Int
    /// The default match's inline completion: the untyped remainder, shown selected in the field.
    var inline = ""
    /// Another tab already shows this page ("Switch to this tab").
    var tabID: String?
    /// History rows can be deleted from the dropdown (Shift+Delete or ×).
    var removableURL: String?

    var symbol: String {
        switch source {
        case .whatYouTyped, .suggestion: isSearch ? "magnifyingglass" : "globe"
        case .searchHistory: "clock.arrow.circlepath"
        case .history: "clock"
        case .bookmark: "star"
        case .openTab: "square.on.square"
        case .action: PaletteAction(url: url)?.symbol ?? "command"
        }
    }
    /// A browser command (`PaletteAction`), not a page.
    var action: PaletteAction? { source == .action ? PaletteAction(url: url) : nil }
    var isSearch: Bool { if case .search = kind { true } else { false } }
    var url: String { switch kind { case .open(let url), .search(let url): url } }
}

@MainActor
struct OmniboxEngine {
    let state: BrowserState
    static let maxResults = 8

    private var index: OmniboxHistoryIndex { state.omniboxHistory }

    func matches(for input: OmniboxInput, remote: [String], zeroSuggest: Bool) -> [OmniboxMatch] {
        index.update(state)
        if input.text.isEmpty || zeroSuggest { return onFocus() }
        var results = whatYouTyped(input) + searchHistory(input) + suggestions(input, remote: remote) + actions(input)
        let (pages, best) = navigation(input)
        if let best { results.append(best) }
        results += pages
        // Highest relevance wins; one row per destination, the default first, then at most eight.
        // A dropped duplicate still lends its open tab and removability to the row that won.
        var seen: [String: Int] = [:], out: [OmniboxMatch] = []
        for match in results.enumerated().sorted(by: { $0.element.relevance == $1.element.relevance
            ? $0.offset < $1.offset : $0.element.relevance > $1.element.relevance }).map(\.element) {
            let key = match.isSearch ? "search:" + match.title.lowercased() : OmniboxURL.key(match.url)
            if let index = seen[key] {
                if index < out.count {
                    out[index].tabID = out[index].tabID ?? match.tabID
                    out[index].removableURL = out[index].removableURL ?? match.removableURL
                }
                continue
            }
            seen[key] = out.count < Self.maxResults ? out.count : Int.max
            if out.count < Self.maxResults { out.append(match) }
        }
        if !out.isEmpty, out[0].inline.isEmpty == false, !input.allowsInline { out[0].inline = "" }
        for index in out.indices.dropFirst() { out[index].inline = "" }
        return out
    }

    private func whatYouTyped(_ input: OmniboxInput) -> [OmniboxMatch] {
        let engine = state.searchEngine
        var out = [OmniboxMatch(kind: .search(engine.searchURL(input.text)), source: .whatYouTyped, title: input.text,
                                subtitle: "\(engine.name) Search", fill: input.text, relevance: input.kind == .url ? 1150 : 1300)]
        if input.kind == .url, let url = try? AddressResolver.resolve(input.text, engine: engine) {
            out.append(OmniboxMatch(kind: .open(url), source: .whatYouTyped, title: OmniboxURL.display(url),
                                    subtitle: "", fill: input.text, relevance: 1200))
        }
        return out
    }

    /// Earlier searches from history, shown as search rows.
    private func searchHistory(_ input: OmniboxInput) -> [OmniboxMatch] {
        guard state.searchShowsHistory, input.kind != .url else { return [] }
        let needle = input.text.lowercased()
        var best: [String: (String, Double)] = [:]
        for (terms, visit) in index.searches {
            guard terms.lowercased() != needle,
                  terms.lowercased().hasPrefix(needle) || OmniboxURL.words(terms).contains(where: { $0.hasPrefix(needle) }) else { continue }
            let score = OmniboxScore.frecency(visits: visit.visits ?? 1, typed: visit.typed ?? 0, time: visit.time)
            if score > best[terms.lowercased()]?.1 ?? -1 { best[terms.lowercased()] = (terms, score) }
        }
        return best.values.sorted { $0.1 > $1.1 }.prefix(3).map { terms, score in
            OmniboxMatch(kind: .search(state.searchEngine.searchURL(terms)), source: .searchHistory, title: terms,
                         subtitle: "", fill: terms, relevance: 1240 + Int(39 * score))
        }
    }

    /// Up to three browser commands or settings named like the input, between searches and pages (1215 down).
    private func actions(_ input: OmniboxInput) -> [OmniboxMatch] {
        guard input.kind != .url else { return [] }
        // Only what applies here: splitting a split tab or closing a split that isn't there would do nothing.
        let split = state.activeTabID.flatMap { state.splitGroup(of: $0) } != nil
        let applicable = PaletteAction.matching(input.text).filter { $0.id != (split ? "split" : "unsplit") }
            .filter { $0.id != "moveToWindow" || (state.tabs.count > 1 && !state.isPrivate) }
        return applicable.prefix(3).enumerated().map { index, action in
            OmniboxMatch(kind: .open(action.url), source: .action, title: action.title, subtitle: action.detail.isEmpty ? action.shortcut : action.detail,
                         fill: action.title, relevance: 1215 - index)
        }
    }

    private func suggestions(_ input: OmniboxInput, remote: [String]) -> [OmniboxMatch] {
        remote.prefix(5).enumerated().map { index, text in
            OmniboxMatch(kind: .search(state.searchEngine.searchURL(text)), source: .suggestion, title: text,
                         subtitle: "", fill: text, relevance: 1230 - index)
        }
    }

    /// History, bookmarks and open tabs merged per page, plus the best inline-autocompletion.
    private func navigation(_ input: OmniboxInput) -> ([OmniboxMatch], OmniboxMatch?) {
        // History's pages as the index has them; bookmarks and open tabs are merged into copies of only the pages they touch.
        let history = state.searchShowsHistory ? index.pages : [:]
        var pages: [String: OmniboxPage] = [:]
        for bookmark in state.bookmarks {
            let key = OmniboxURL.key(bookmark.url)
            var page = pages[key] ?? history[key] ?? OmniboxPage(url: bookmark.url, title: bookmark.title)
            page.bookmarked = true
            if page.title.isEmpty { page.title = bookmark.title; page.text = nil }
            pages[key] = page
        }
        let switching = state.browserPreferences.showSwitchToTabSuggestions ?? true
        for tab in state.tabs where tab.id != state.activeTabID && tab.spaceID == state.activeSpaceID && AddressResolver.isWebURL(tab.url) {
            let key = OmniboxURL.key(tab.url)
            var page = pages[key] ?? history[key] ?? OmniboxPage(url: tab.url, title: tab.displayTitle)
            if switching { page.tabID = page.tabID ?? tab.id }
            if page.title.isEmpty { page.title = tab.displayTitle; page.text = nil }
            pages[key] = page
        }

        // Every page is scored; rows are made only for the best few, as at most `maxResults` are shown.
        var scored: [(page: OmniboxPage, relevance: Int)] = []
        var hosts: [String: (page: OmniboxPage, score: Double)] = [:]
        func consider(_ page: OmniboxPage) {
            let text = page.text ?? OmniboxText(title: page.title, url: page.url)
            let topicality = OmniboxScore.topicality(terms: input.terms, stripped: input.stripped, text: text)
            guard topicality > 0 else { return }
            let frecency = page.frecency
            let withinHost = input.stripped.count <= text.host.count
            // Within the host any visited site completes; past it only pages with a strong history do, and the typed
            // address stays the default otherwise.
            if !input.stripped.isEmpty, text.page.hasPrefix(input.stripped), withinHost ? page.hostInlineable : page.inlineable {
                let target = withinHost ? text.host : text.page
                if frecency > hosts[target]?.score ?? -1 { hosts[target] = (page, frecency) }
            }
            scored.append((page, 900 + Int(299 * topicality * frecency)))
        }
        for (key, page) in history where pages[key] == nil { consider(page) }
        for page in pages.values { consider(page) }
        let matches = scored.sorted { $0.relevance > $1.relevance }.prefix(Self.maxResults * 4).map { match(for: $0.page, relevance: $0.relevance) }
        guard let (target, best) = hosts.max(by: { $0.value.score < $1.value.score }).map({ ($0.key, $0.value.page) }) else {
            return (matches, nil)
        }
        // Completing within the host lands on the host root ("git" → github.com).
        let isHost = !target.contains("/")
        let destination = isHost ? (OmniboxURL.root(best.url) ?? best.url) : best.url
        var top = match(for: best, url: destination, title: isHost ? ((pages[target] ?? history[target])?.title ?? target) : best.title)
        top.relevance = input.allowsInline ? 1410 + Int(3 * best.frecency) : 1100 + Int(99 * best.frecency)
        top.inline = String(target.dropFirst(min(target.count, input.stripped.count)))
        return (matches, top)
    }

    private func match(for page: OmniboxPage, url: String? = nil, title: String? = nil, relevance: Int = 0) -> OmniboxMatch {
        let url = url ?? page.url, title = (title ?? page.title).isEmpty ? OmniboxURL.display(url) : (title ?? page.title)
        let source: OmniboxMatch.Source = page.inHistory ? .history : page.bookmarked ? .bookmark : .openTab
        return OmniboxMatch(kind: .open(url), source: source, title: title, subtitle: OmniboxURL.display(url),
                            fill: OmniboxURL.display(url), relevance: relevance, tabID: page.tabID, removableURL: page.inHistory ? page.url : nil)
    }

    /// Focusing the field (empty, or the untouched page address): recent searches first, as in
    /// recent searches, then most visited pages. The current page is left out.
    private func onFocus() -> [OmniboxMatch] {
        guard state.searchShowsHistory else { return [] }
        var seen = Set<String>(), searches: [OmniboxMatch] = []
        for (terms, visit) in index.searches {
            if searches.count == 5 { break }
            guard seen.insert(terms.lowercased()).inserted else { continue }
            searches.append(OmniboxMatch(kind: .search(state.searchEngine.searchURL(terms)), source: .searchHistory, title: terms,
                                         subtitle: "", fill: terms, relevance: 1300, removableURL: visit.url))
        }
        let current = state.activeTab.map { OmniboxURL.key($0.url) }
        let pages = mostVisited().filter { OmniboxURL.key($0.url) != current }
        return Array((searches + pages).prefix(Self.maxResults))
    }

    /// Most visited pages by frecency.
    private func mostVisited() -> [OmniboxMatch] {
        guard state.searchShowsHistory else { return [] }
        var seen = Set<String>()
        return index.visits.filter { seen.insert(OmniboxURL.key($0.url)).inserted }
            .map { ($0, OmniboxScore.frecency(visits: $0.visits ?? 1, typed: $0.typed ?? 0, time: $0.time)) }
            .sorted { $0.1 > $1.1 }.prefix(6)
            .map { visit, score in
                let tab = state.tabs.first { $0.id != state.activeTabID && $0.spaceID == state.activeSpaceID && OmniboxURL.key($0.url) == OmniboxURL.key(visit.url) }
                return OmniboxMatch(kind: .open(visit.url), source: .history, title: visit.title.isEmpty ? OmniboxURL.display(visit.url) : visit.title,
                                    subtitle: OmniboxURL.display(visit.url), fill: OmniboxURL.display(visit.url), relevance: 900 + Int(299 * score),
                                    tabID: (state.browserPreferences.showSwitchToTabSuggestions ?? true) ? tab?.id : nil, removableURL: visit.url)
            }
    }
}
