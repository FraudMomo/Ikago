import Foundation

/// What a Chromium page found it can't play.
enum UnplayableMedia: String, Sendable {
    /// An `encrypted` event: protected media (DRM), which only WebKit plays.
    case protected
    /// An `error` event of "not supported" or "decode": usually H.264 or AAC, which Chromium here has no decoder for.
    case undecodable
}

/// "Video on tiktok.com may not play in Chromium": a suggestion, never an action. One at a time per window, for the
/// tab and site that reported it.
struct EngineSuggestion: Equatable, Sendable {
    let tabID: String
    /// The registrable domain a rule would name (`BrowserState.siteForRule`).
    let site: String
    let kind: UnplayableMedia

    var title: String { "Play \(site) in WebKit?" }
    var detail: String { kind == .protected ? "Its protected video or music won’t play in Chromium." : "Its video uses a format Chromium can’t play." }
}

/// The suggestion state machine of one window. A page reports (`report`); the person opens the tab in WebKit once,
/// always (a site rule, through `BrowserState.setSiteEngine`), closes it for this window (`hide`) or turns it off for the
/// site (`turnOff`: saved in `siteSuggestionsOff`, except in a private window, which never remembers). Nothing here
/// changes an engine.
@MainActor
struct EngineSuggestions {
    private(set) var current: EngineSuggestion?
    /// Sites put away for this window only: Close, and every choice in a private window.
    private(set) var hidden: Set<String> = []

    /// The site a Chromium page at `url` suggests WebKit for, or nil: the setting is off, X (its video is translated
    /// or played natively), or a site the person turned it off for (the card's ×) or closed it for. A Chromium rule
    /// doesn't silence it: a site switched to Chromium by hand is the one whose video can then fail, and the card only
    /// asks (a WebKit rule never reaches here, its page isn't on Chromium).
    static func site(for url: String, preferences: BrowserPreferences, hidden: Set<String> = []) -> String? {
        guard preferences.suggestsWebKit ?? true, let site = BrowserState.siteForRule(url),
              !MediaTranslationShim.hosts.contains(site),
              !hidden.contains(site), !(preferences.siteSuggestionsOff ?? []).contains(site) else { return nil }
        return site
    }

    /// A Chromium page in `tabID` has media it can't play. True when this is a new suggestion to show.
    @discardableResult
    mutating func report(tabID: String, url: String, kind: UnplayableMedia, preferences: BrowserPreferences) -> Bool {
        guard let site = Self.site(for: url, preferences: preferences, hidden: hidden),
              current?.tabID != tabID || current?.site != site else { return false }
        current = EngineSuggestion(tabID: tabID, site: site, kind: kind)
        return true
    }

    /// The suggestion no longer applies (the tab moved on, changed engine or closed).
    mutating func clear() { current = nil }

    /// Close: gone for this window.
    mutating func hide() {
        guard let current else { return }
        hidden.insert(current.site)
        self.current = nil
    }

    /// The card's ×: remembered for the site, except in a private window.
    mutating func turnOff(preferences: inout BrowserPreferences, isPrivate: Bool) {
        guard let current else { return }
        if isPrivate {
            hidden.insert(current.site)
        } else {
            preferences.siteSuggestionsOff = Array(Set((preferences.siteSuggestionsOff ?? []) + [current.site])).sorted()
        }
        self.current = nil
    }
}
