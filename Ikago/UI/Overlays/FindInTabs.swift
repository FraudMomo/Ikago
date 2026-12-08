import SwiftUI

/// Find in All Tabs: the find bar's All Tabs toggle searches every tab of the window. Pages that are awake are searched
/// for their text in an isolated world; tabs that are asleep, and those that don't answer in time, by title and address.
/// Each tab is one result: how often it matches and the first places it does, in context. Choosing one shows the tab
/// and finds there.
struct TabFindResult: Identifiable, Equatable {
    struct Snippet: Equatable, Hashable { let before: String, match: String, after: String }
    let tabID: String
    let title: String
    let url: String
    /// Matches in the page's text; 0 when only its title or address matched.
    let count: Int
    let snippets: [Snippet]
    /// The page wasn't searched (asleep, or no answer): only its title and address were.
    let titleOnly: Bool
    var id: String { tabID }
}

@MainActor
enum TabFinder {
    static let timeout: Duration = .seconds(2)
    static let maxSnippets = 2, maxCount = 999

    /// Searches `tabs` (with the page of each tab that is awake) for `text`; the best matches first.
    static func search(_ text: String, matchCase: Bool, in tabs: [(tab: TabItem, page: WebTab?)]) async -> [TabFindResult] {
        let found = Found()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            found.done = done
            found.remaining = tabs.count
            if tabs.isEmpty { return found.finish() }
            for (tab, page) in tabs {
                Task { @MainActor in
                    var answer: (count: Int, snippets: [TabFindResult.Snippet])?
                    if let page { answer = await self.answer(from: page, text: text, matchCase: matchCase) }
                    found.add(result(tab, text: text, matchCase: matchCase, answer: answer))
                }
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                found.finish()
            }
        }
        return found.results.sorted { ($0.count, $0.titleOnly ? 0 : 1) > ($1.count, $1.titleOnly ? 0 : 1) }
    }

    /// Collects results until every tab answered or time ran out.
    private final class Found {
        var results: [TabFindResult] = []
        var remaining = 0
        var done: CheckedContinuation<Void, Never>?
        func add(_ result: TabFindResult?) {
            guard done != nil else { return }
            if let result { results.append(result) }
            remaining -= 1
            if remaining == 0 { finish() }
        }
        func finish() { done?.resume(); done = nil }
    }

    private static func answer(from page: WebTab, text: String, matchCase: Bool) async -> (count: Int, snippets: [TabFindResult.Snippet])? {
        guard let value = try? await page.callAsync(body(text, matchCase: matchCase)) as? [String: Any],
              let count = (value["count"] as? NSNumber)?.intValue else { return nil }
        let snippets = (value["snippets"] as? [[String: String]] ?? []).prefix(maxSnippets).map {
            TabFindResult.Snippet(before: $0["before"] ?? "", match: $0["match"] ?? "", after: $0["after"] ?? "")
        }
        return (min(max(count, 0), maxCount), Array(snippets))
    }

    private static func result(_ tab: TabItem, text: String, matchCase: Bool,
                               answer: (count: Int, snippets: [TabFindResult.Snippet])?) -> TabFindResult? {
        if let answer, answer.count > 0 {
            return TabFindResult(tabID: tab.id, title: tab.displayTitle, url: tab.url, count: answer.count, snippets: answer.snippets, titleOnly: false)
        }
        let options: String.CompareOptions = matchCase ? [] : [.caseInsensitive]
        guard tab.displayTitle.range(of: text, options: options) != nil || tab.url.range(of: text, options: options) != nil else { return nil }
        return TabFindResult(tabID: tab.id, title: tab.displayTitle, url: tab.url, count: 0, snippets: [], titleOnly: answer == nil)
    }

    /// Counts `text` in the page's visible text and returns the first matches with some words around them. The text is
    /// handed over as JSON, never pasted into the script.
    static func body(_ text: String, matchCase: Bool) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [text, matchCase])) ?? Data("[\"\", false]".utf8)
        return """
            const [raw, cs] = \(String(decoding: data, as: UTF8.self));
            const root = document.body || document.documentElement;
            const text = (root ? root.innerText : '').slice(0, 5000000);
            const hay = cs ? text : text.toLowerCase(), needle = cs ? raw : raw.toLowerCase();
            const snippets = [];
            let count = 0, at = 0;
            if (needle.length) {
                while ((at = hay.indexOf(needle, at)) !== -1 && count < \(maxCount)) {
                    if (snippets.length < \(maxSnippets)) {
                        const clean = s => s.replace(/\\s+/g, ' ');
                        snippets.push({ before: clean(text.slice(Math.max(0, at - 48), at)), match: text.slice(at, at + needle.length),
                                        after: clean(text.slice(at + needle.length, at + needle.length + 64)) });
                    }
                    count++; at += needle.length;
                }
            }
            return { count, snippets };
            """
    }
}

/// The results under the find bar: one row per tab, its icon, title and count, then where it matched.
struct TabFindResultsView: View {
    @Bindable var model: FindBarModel
    let state: BrowserState
    let colors: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(header).font(.system(size: 11, weight: .medium)).foregroundStyle(colors.secondary)
                Spacer()
                if model.searchingTabs { ProgressView().controlSize(.mini) }
            }
            .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 6)
            if !model.tabResults.isEmpty {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(model.tabResults) { result in
                            TabFindRow(result: result, tab: state.tab(result.tabID), active: result.tabID == state.activeTabID, colors: colors) {
                                model.onOpenTabResult(result.tabID)
                            }
                        }
                    }
                    .padding(.horizontal, 6).padding(.bottom, 6)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 360)
            }
        }
        .frame(width: 420)
        .modalSurface(colors, radius: Radius.card)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.ikagoQuick, value: model.tabResults)
    }

    private var header: String {
        if model.text.isEmpty { return "Type to search every tab in this window" }
        let pages = model.tabResults.count
        if pages == 0 { return model.searchingTabs ? "Searching tabs…" : "No tabs match" }
        return pages == 1 ? "1 tab" : "\(pages) tabs"
    }
}

private struct TabFindRow: View {
    let result: TabFindResult
    let tab: TabItem?
    let active: Bool
    let colors: Palette
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 9) {
                Group {
                    if let tab { FaviconView(tab: tab, size: 16) } else { Image(systemName: "globe").font(.system(size: 13)) }
                }
                .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(result.title.isEmpty ? OmniboxURL.display(result.url) : result.title)
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(colors.text).lineLimit(1).fadeTruncated()
                        Spacer(minLength: 4)
                        Text(result.count > 0 ? "\(result.count)\(result.count >= TabFinder.maxCount ? "+" : "")"
                             : "Title")
                            .font(.system(size: 11).monospacedDigit()).foregroundStyle(colors.secondary).fixedSize()
                    }
                    ForEach(result.snippets, id: \.self) { snippet in
                        Text("\(Text(snippet.before).foregroundStyle(colors.secondary))\(Text(snippet.match).foregroundStyle(colors.text).bold())\(Text(snippet.after).foregroundStyle(colors.secondary))")
                            .font(.system(size: 11.5)).lineLimit(2)
                    }
                    if result.snippets.isEmpty {
                        Text(result.titleOnly ? "Asleep: its title or address matches" : "Its title or address matches")
                            .font(.system(size: 11.5)).foregroundStyle(colors.secondary).lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(colors.text.opacity(hovering ? 0.08 : active ? 0.05 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Show this tab and find there")
    }
}
