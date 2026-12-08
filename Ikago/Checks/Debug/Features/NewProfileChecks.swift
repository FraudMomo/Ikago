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
        check(state.glassLevel == .off
              && prefs.translucentSidebar == true && prefs.sidebarCompact == nil, "new profiles start with the docked sidebar look")
        check(state.groupLabelStyle == .colorPill, "new profiles use color pills")
        check(prefs.preferredEngine == BrowserState.newProfileEngine && prefs.chromiumVideoTranslation == false,
              "new profiles start on Chromium with video translation off")
        check(prefs.resourcePolicy == .balanced, "new profiles start on Balanced: unused tabs sleep after 2 hours, warnings reclaim")
        check(state.searchEngine == .google && state.addressStyle == .floating && !state.showsBookmarksBar && state.showsPinnedGrid,
              "new profiles search with Google from the floating bar")
        check(state.chromeLayout == .addressInSidebar, "new profiles get the standard layout for the address in the sidebar")
        state.browserPreferences.addressAbovePage = true
        check(state.chromeLayout == .addressInBar && state.otherChromeLayout == .addressInSidebar,
              "moving the address above the page brings its own standard layout")
        state.chromeLayout.place(.history, in: .abovePageTrailing)
        state.browserPreferences.addressAbovePage = nil
        check(state.chromeLayout == .addressInSidebar, "moving it back brings the sidebar's layout back")
        state.browserPreferences.sidebarTopTabs = true
        check(state.chromeLayout.contains(.history, in: .abovePageTrailing) && state.chromeLayout.toolbarLeading == [.back, .forward, .reload],
              "Top Tabs uses the bar's layout, with the change made there")
        state.browserPreferences.sidebarTopTabs = nil
        check(state.chromeLayout == .addressInSidebar, "and leaving Top Tabs brings the sidebar's back")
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
