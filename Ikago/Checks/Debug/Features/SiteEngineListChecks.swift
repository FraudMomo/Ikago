#if DEBUG
import Foundation

/// The ready-made site lists (`SiteEngineList`) and the "Play it in WebKit?" suggestion (`EngineSuggestions`):
/// every host is a clean site that normalizes to itself and sits in one list only, saved choices by list id still
/// work, and the suggestion's states (report, Close, the ×, Always, private) behave. `suggestions(base:)`
/// runs the real flow against a Chromium page that fires the events (`scripts/fixtures/media-problem.html`).
@MainActor
enum SiteEngineListChecks {
    static func run() async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST siteenginelist \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        defer { print("IKTEST siteenginelistchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)") }

        // The lists.
        let lists = SiteEngineList.all
        let all = lists.flatMap(\.sites)
        print("IKTEST siteenginelist lists=\(lists.count) sites=\(all.count) " + lists.map { "\($0.id)=\($0.sites.count)" }.joined(separator: " "))
        check(["social", "video", "music", "calls", "google", "shopping"].allSatisfy { id in lists.contains { $0.id == id } }, "the saved lists keep their ids")
        check(Set(lists.map(\.id)).count == lists.count && lists.allSatisfy { !$0.sites.isEmpty && !$0.reason.isEmpty && !$0.title.isEmpty }, "ids are unique and every list has sites and a reason")
        let notClean = all.filter { SiteEngines.normalizedSite($0) != $0 }
        check(notClean.isEmpty, "every host normalizes to itself (\(notClean.prefix(5)))")
        let duplicates = Dictionary(grouping: all, by: { $0 }).filter { $1.count > 1 }.keys.sorted()
        check(duplicates.isEmpty, "no site is in two lists (\(duplicates.prefix(5)))")
        for site in ["tiktok.com", "youtube.com", "svtplay.se", "tv4play.se", "tv.nrk.no", "bbc.co.uk", "netflix.com", "spotify.com"] {
            check(all.contains(site), "\(site) is listed")
        }
        check(SiteEngineList.sites(matching: "tik").contains { $0.site == "tiktok.com" && $0.list.id == "social" }
              && SiteEngineList.sites(matching: " ").isEmpty && SiteEngineList.sites(matching: "zzzz-none").isEmpty, "searching finds a site and its list")

        var preferences = BrowserPreferences()
        preferences.siteEngineLists = ["social": "webkit", "video": "webkit", "google": "chromium"]
        func rule(_ host: String) -> BrowserEngine? { SiteEngines.rule(forHost: host, preferences: preferences) }
        check(rule("www.tiktok.com") == .webkit && rule("tv.nrk.no") == .webkit && rule("www.bbc.co.uk") == .webkit && rule("music.youtube.com") == .webkit
              && rule("mail.google.com") == .chromium && rule("example.org") == nil && rule("zoom.us") == nil, "a list's engine reaches its sites and their subdomains, and unset lists follow the default")
        preferences.siteEngines = ["tiktok.com": "chromium"]
        check(rule("www.tiktok.com") == .chromium, "a site of the person's own beats its list")
        preferences.siteEngines = ["apple.com": "chromium", "music.apple.com": "webkit", "chromium": "nonsense"]
        check(rule("beta.music.apple.com") == .webkit && rule("www.apple.com") == .chromium && rule("tv.apple.com") == .webkit,
              "the most specific site wins, a person's own or a list's")

        // The suggestion.
        var suggestions = EngineSuggestions()
        let prefs = BrowserPreferences()
        check(suggestions.report(tabID: "a", url: "https://www.tiktok.com/@x/video/1", kind: .undecodable, preferences: prefs)
              && suggestions.current == EngineSuggestion(tabID: "a", site: "tiktok.com", kind: .undecodable), "a report suggests the site's registrable domain")
        check(!suggestions.report(tabID: "a", url: "https://m.tiktok.com/", kind: .protected, preferences: prefs), "the same tab and site don't suggest twice")
        check(suggestions.report(tabID: "b", url: "https://netflix.com/watch/1", kind: .protected, preferences: prefs) && suggestions.current?.tabID == "b", "another tab's report replaces it")
        check(!suggestions.report(tabID: "c", url: "https://x.com/home", kind: .undecodable, preferences: prefs)
              && !suggestions.report(tabID: "c", url: "https://twitter.com/", kind: .protected, preferences: prefs), "X is left to its own video handling")
        var off = prefs
        off.suggestsWebKit = false
        check(EngineSuggestions.site(for: "https://tiktok.com/", preferences: off) == nil && EngineSuggestions.site(for: "https://tiktok.com/", preferences: prefs) == "tiktok.com", "the setting turns suggestions off")
        var ruled = prefs
        ruled.siteEngines = ["tiktok.com": "chromium"]
        check(EngineSuggestions.site(for: "https://tiktok.com/", preferences: ruled) == "tiktok.com", "a site the person switched to Chromium still gets the suggestion")
        ruled.siteEngines = nil
        ruled.siteEngineLists = ["social": "chromium"]
        check(EngineSuggestions.site(for: "https://tiktok.com/", preferences: ruled) == "tiktok.com", "nor does a list set to Chromium silence it")
        ruled.siteEngines = ["tiktok.com": "chromium"]
        ruled.siteSuggestionsOff = ["tiktok.com"]
        check(EngineSuggestions.site(for: "https://tiktok.com/", preferences: ruled) == nil, "but the × for the site does, whatever its rule")
        check(EngineSuggestions.site(for: "about:blank", preferences: prefs) == nil && EngineSuggestions.site(for: "file:///a.html", preferences: prefs) == nil
              && EngineSuggestions.site(for: "ikago://home", preferences: prefs) == nil, "only websites suggest")

        var closing = EngineSuggestions()
        closing.report(tabID: "a", url: "https://tiktok.com/", kind: .undecodable, preferences: prefs)
        closing.hide()
        check(closing.current == nil && !closing.report(tabID: "a", url: "https://tiktok.com/", kind: .undecodable, preferences: prefs)
              && closing.report(tabID: "a", url: "https://netflix.com/", kind: .protected, preferences: prefs), "Close hides the site for this window only")

        var saved = prefs
        var turning = EngineSuggestions()
        turning.report(tabID: "a", url: "https://tiktok.com/", kind: .undecodable, preferences: saved)
        turning.turnOff(preferences: &saved, isPrivate: false)
        check(saved.siteSuggestionsOff == ["tiktok.com"] && turning.current == nil
              && EngineSuggestions.site(for: "https://www.tiktok.com/", preferences: saved) == nil, "the × remembers the site in the preferences")
        var privateSaved = prefs
        var privateTurning = EngineSuggestions()
        privateTurning.report(tabID: "a", url: "https://tiktok.com/", kind: .undecodable, preferences: privateSaved)
        privateTurning.turnOff(preferences: &privateSaved, isPrivate: true)
        check(privateSaved.siteSuggestionsOff == nil && !privateTurning.report(tabID: "a", url: "https://tiktok.com/", kind: .undecodable, preferences: privateSaved),
              "a private window remembers nothing, and keeps quiet for its own lifetime")
        // Unset fields aren't written, so an older session's preferences decode to nil for them.
        let older = (try? JSONEncoder().encode(BrowserPreferences())).flatMap { try? JSONDecoder().decode(BrowserPreferences.self, from: $0) }
        check(older != nil && older?.siteSuggestionsOff == nil && older?.suggestsWebKit == nil, "saved sessions without the new fields still load")

        // The window's state: only a Chromium tab on screen, on the site that reported.
        let root = FileManager.default.temporaryDirectory.appending(path: "IkagoSuggestions-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let state = BrowserState(store: SessionStore(directory: root))
        let tab = TabItem(url: "https://www.tiktok.com/", spaceID: state.activeSpaceID)
        state.tabs.append(tab)
        state.activeTabID = tab.id
        tab.engine = .chromium
        state.reportUnplayableMedia(tabID: tab.id, url: tab.url, kind: .undecodable)
        check(state.engineSuggestion?.site == "tiktok.com", "the active Chromium tab shows its suggestion")
        tab.engine = .webkit
        check(state.engineSuggestion == nil, "a tab that moved to WebKit has none")
        tab.engine = .chromium
        state.engineSuggestionPageCommitted(tabID: tab.id, url: "https://www.tiktok.com/foryou")
        check(state.engineSuggestion != nil, "another page of the same site keeps it")
        state.engineSuggestionPageCommitted(tabID: tab.id, url: "https://example.org/")
        check(state.engineSuggestion == nil && state.engineSuggestions.current == nil, "a page on another site ends it")
        state.reportUnplayableMedia(tabID: tab.id, url: "https://example.org/", kind: .protected)
        state.turnOffEngineSuggestion()
        check(state.browserPreferences.siteSuggestionsOff == ["example.org"], "the × is saved by the window's state")
        state.resetEngineSuggestions()
        check(state.browserPreferences.siteSuggestionsOff == nil, "Ask Again clears them")
    }

    /// The real flow in Chromium: events from a page become a suggestion; Open in WebKit and Always answer it.
    static func suggestions(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST enginesuggestion \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        defer { print("IKTEST enginesuggestionchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)") }
        guard BrowserRuntime.runs(.chromium), BrowserRuntime.engine == .chromium else {
            return print("IKTEST enginesuggestion SKIP Chromium is not the engine of this launch")
        }
        let state = browser.state
        func wait(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
            for _ in 0..<Int(seconds * 20) { if condition() { return true }; try? await Task.sleep(for: .milliseconds(50)) }
            return condition()
        }
        func fresh(_ kind: String) -> TabItem? {
            state.engineSuggestions = EngineSuggestions()
            browser.open("\(base)/media-problem.html?kind=\(kind)", inNewTab: true)
            return state.activeTab
        }
        state.browserPreferences.siteSuggestionsOff = nil
        guard let first = fresh("error") else { return check(false, "the page opened") }
        check(await wait(8) { state.engineSuggestion?.kind == .undecodable }, "a video the page can't decode suggests WebKit")
        check(first.engine == .chromium, "and the page stays in Chromium until asked")
        state.hideEngineSuggestion()
        check(state.engineSuggestion == nil, "Close puts it away")

        guard let second = fresh("encrypted") else { return check(false, "the page opened") }
        check(await wait(8) { state.engineSuggestion?.kind == .protected }, "an encrypted event (protected media) suggests WebKit")
        browser.openSuggestionInWebKit()
        check(await wait(8) { second.engine == .webkit && second.url.contains("media-problem") }, "Open in WebKit moves this tab, with no rule")
        check(state.browserPreferences.siteEngines == nil && state.engineSuggestion == nil, "Open in WebKit makes no rule")

        guard let third = fresh("encrypted") else { return check(false, "the page opened") }
        check(await wait(8) { state.engineSuggestion != nil }, "a new tab suggests it again")
        let site = state.engineSuggestion?.site ?? ""
        browser.alwaysOpenSuggestionInWebKit()
        check(state.browserPreferences.siteEngines?[site] == BrowserEngine.webkit.rawValue, "Always saves a WebKit rule for \(site)")
        check(await wait(8) { third.engine == .webkit }, "and the tab follows it")

        // With the rule the site is the person's choice: no more suggestions.
        guard let fourth = fresh("encrypted") else { return check(false, "the page opened") }
        check(await wait(8) { fourth.engine == .webkit }, "the site opens in WebKit now")

        // A site the person switched to Chromium by hand is the one whose video can then fail: its rule never silences
        // the card, whether the tab opens there or is moved there from WebKit.
        state.setSiteEngine(.chromium, for: site)
        guard let fifth = fresh("encrypted") else { return check(false, "the page opened") }
        check(await wait(8) { fifth.engine == .chromium && state.engineSuggestion?.kind == .protected }, "a site with a Chromium rule still suggests WebKit")
        state.setSiteEngine(.webkit, for: site)
        check(await wait(8) { fifth.engine == .webkit }, "the tab follows a WebKit rule")
        state.engineSuggestions = EngineSuggestions()
        state.setSiteEngine(.chromium, for: site)
        check(await wait(8) { fifth.engine == .chromium && state.engineSuggestion?.kind == .protected },
              "a tab switched to Chromium by a rule suggests WebKit when its video can't play")
        state.setSiteEngine(nil, for: site)
        state.browserPreferences.siteEngines = nil
        state.browserPreferences.siteSuggestionsOff = [site]
        guard fresh("encrypted") != nil else { return check(false, "the page opened") }
        try? await Task.sleep(for: .seconds(3))
        check(state.engineSuggestion == nil, "a site turned off stays quiet")
        state.browserPreferences.siteSuggestionsOff = nil
    }
}
#endif
