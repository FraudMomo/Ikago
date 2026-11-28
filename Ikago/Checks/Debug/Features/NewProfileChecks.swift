#if DEBUG
import Foundation

/// A new profile's defaults, the welcome page's place among internal pages, and Settings search. Part of `featurechecks`.
@MainActor
enum NewProfileChecks {
    static func run(_ check: (Bool, String) -> Void) {
        let directory = FileManager.default.temporaryDirectory.appending(path: "IkagoNewProfile-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SessionStore(directory: directory)
        let state = BrowserState(store: store)
        check(!BrowserState.isRealProfile(store) && !state.pendingWelcome, "check profiles keep the built-in defaults")

        state.applyNewProfileDefaults()
        let prefs = state.browserPreferences
        check(!state.useGlass
              && prefs.translucentSidebar == true && prefs.sidebarCompact == nil, "new profiles start with the docked sidebar look")
        check(state.groupLabelStyle == .colorPill, "new profiles use color pills")
        check(prefs.preferredEngine == BrowserState.newProfileEngine && prefs.chromiumVideoTranslation == false,
              "new profiles start on Chromium with video translation off")
        check(prefs.resourcePolicy == .balanced, "new profiles start on Balanced: unused tabs sleep after 2 hours, warnings reclaim")
        check(state.searchEngine == .google && state.addressStyle == .floating && !state.showsBookmarksBar && state.showsPinnedGrid,
              "new profiles search with Google from the floating bar")
        check(state.chromeLayout.sidebarTop == [.sidebarToggle, .back, .forward]
              && state.chromeLayout.sidebarBottom == [.spaces, .newSpace, .settings], "new profiles get the clean sidebar controls")
        state.saveNow()
        let restored = BrowserState(store: store)
        check(restored.groupLabelStyle == .colorPill && restored.browserPreferences.preferredEngine == .chromium,
              "new-profile defaults are saved as the profile's own values")

        check(InternalPage(url: "ikago://welcome") == .welcome && !BrowserState.isReopenableInternalPage(InternalPage.welcome.url),
              "the welcome page opens from ikago://welcome and isn't reopened")
        check(SettingsSearch.results(for: "https").first?.title == "Always require HTTPS"
              && SettingsSearch.results(for: "translate x").contains { $0.category == .general }
              && SettingsSearch.results(for: "zzzz").isEmpty, "Settings search finds settings by title and keyword")
        check(Set(SettingsSearch.index.map(\.id)).count == SettingsSearch.index.count, "Settings search entries are unique")
        let lost = SettingsSearch.index.filter { !$0.category.subpages.isEmpty && $0.category.subpage(containing: $0.section) == nil }
        check(lost.isEmpty, "every Settings search entry opens a sub-page with its section \(lost.map(\.title))")
    }
}
#endif
