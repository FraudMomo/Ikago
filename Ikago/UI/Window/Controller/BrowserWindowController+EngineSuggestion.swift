import AppKit

/// The answers to "Play tiktok.com in WebKit?" (`EngineSuggestionCard`).
extension BrowserWindowController {
    /// Open in WebKit: this tab now, no rule.
    func openSuggestionInWebKit() {
        guard let suggestion = state.engineSuggestion else { return }
        state.engineSuggestions.clear()
        content.controller(for: suggestion.tabID)?.openInWebKit()
    }

    /// Always: a rule for the site; its open tabs follow (`siteEnginesChanged`) once its sign-ins have moved.
    func alwaysOpenSuggestionInWebKit() {
        guard let suggestion = state.engineSuggestion else { return }
        state.engineSuggestions.clear()
        state.setSiteEngine(.webkit, for: suggestion.site)
    }
}
