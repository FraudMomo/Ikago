import Foundation

/// The window's "may not play in Chromium" suggestion (`EngineSuggestions`): reported by a tab's page, shown in the
/// sidebar's footer or at the top right (`EngineSuggestionCard`), answered by `BrowserWindowController`.
extension BrowserState {
    /// The suggestion to show now: still true for its tab, which is on screen, on the same site, in Chromium.
    var engineSuggestion: EngineSuggestion? {
        guard let suggestion = engineSuggestions.current, let tab = tab(suggestion.tabID), tab.engine == .chromium,
              Self.siteForRule(tab.url) == suggestion.site, visibleTabIDs.contains(suggestion.tabID) else { return nil }
        return suggestion
    }

    func reportUnplayableMedia(tabID: String, url: String, kind: UnplayableMedia) {
        engineSuggestions.report(tabID: tabID, url: url, kind: kind, preferences: browserPreferences)
    }

    /// A page committed in `tabID`: a suggestion for another site there is over.
    func engineSuggestionPageCommitted(tabID: String, url: String) {
        guard let current = engineSuggestions.current, current.tabID == tabID, Self.siteForRule(url) != current.site else { return }
        engineSuggestions.clear()
    }

    func hideEngineSuggestion() { engineSuggestions.hide() }

    func turnOffEngineSuggestion() { engineSuggestions.turnOff(preferences: &browserPreferences, isPrivate: isPrivate) }

    /// Settings: the sites whose suggestion was turned off, so it can ask again.
    func resetEngineSuggestions() {
        browserPreferences.siteSuggestionsOff = nil
    }
}
