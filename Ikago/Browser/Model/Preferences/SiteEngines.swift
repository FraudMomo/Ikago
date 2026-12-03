import Foundation

/// Which engine opens which site. A site's own rule comes first, then the engine of the Space the tab is in
/// (`SpaceProfile.engine`), then the default engine (Settings ▸ Engine). Ready-made lists (`SiteEngineList`) can be
/// assigned to an engine as a whole; the person's own sites win over them. A rule for a host covers its subdomains, and
/// the most specific rule wins (music.apple.com over apple.com).
@MainActor
enum SiteEngines {
    /// The engine for a page at `url` in a window with these preferences, in a Space with `spaceEngine`, limited to the
    /// engines running in this launch: an engine that isn't running (Chromium before a relaunch) hands over to the next
    /// choice. Private windows use the default engine.
    static func engine(for url: String, preferences: BrowserPreferences, spaceEngine: BrowserEngine? = nil, isPrivate: Bool) -> BrowserEngine {
        guard !isPrivate else { return BrowserRuntime.engine }
        if let chosen = rule(for: url, preferences: preferences), BrowserRuntime.runs(chosen) { return chosen }
        if let spaceEngine, BrowserRuntime.runs(spaceEngine) { return spaceEngine }
        return BrowserRuntime.engine
    }

    /// The engine a rule assigns to `url`, if any, whether or not that engine is running.
    static func rule(for url: String, preferences: BrowserPreferences) -> BrowserEngine? {
        guard let parsed = URL(string: url), ["http", "https"].contains(parsed.scheme?.lowercased() ?? ""),
              let host = parsed.host?.lowercased() else { return nil }
        return rule(forHost: host, preferences: preferences)
    }

    static func rule(forHost host: String, preferences: BrowserPreferences) -> BrowserEngine? {
        // From the host itself up through its parent domains: the first, most specific site with a rule wins, the
        // person's own before a list's (music.apple.com over apple.com; a site of theirs over its list).
        let own = preferences.siteEngines ?? [:], lists = preferences.siteEngineLists ?? [:]
        var site = Substring(host)
        while !site.isEmpty {
            let key = String(site)
            if let engine = own[key].flatMap(BrowserEngine.init(rawValue:)) { return engine }
            for id in (SiteEngineList.index[key] ?? []).reversed() {
                if let engine = lists[id].flatMap(BrowserEngine.init(rawValue:)) { return engine }
            }
            guard let dot = site.firstIndex(of: ".") else { break }
            site = site[site.index(after: dot)...]
        }
        return nil
    }

    /// "https://www.Example.com/path" or "example.com" → "example.com"; nil when it isn't a host name.
    static func normalizedSite(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !value.contains("://") { value = "https://" + value }
        guard var host = URL(string: value)?.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."),
              host.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// The engines a launch with these preferences needs: the default, plus any engine a rule or a Space assigns.
    static func engines(for preferences: BrowserPreferences, spaces: [SpaceProfile] = []) -> Set<BrowserEngine> {
        var engines: Set<BrowserEngine> = [preferences.preferredEngine]
        engines.formUnion(spaces.compactMap(\.engine))
        engines.formUnion((preferences.siteEngines ?? [:]).values.compactMap(BrowserEngine.init(rawValue:)))
        engines.formUnion((preferences.siteEngineLists ?? [:]).values.compactMap(BrowserEngine.init(rawValue:)))
        return engines
    }

    /// Sites whose engine differs between two sets of preferences (same default engine): their logins should move.
    static func changedSites(from old: BrowserPreferences, to new: BrowserPreferences) -> [(site: String, from: BrowserEngine, to: BrowserEngine)] {
        var sites = Set((old.siteEngines ?? [:]).keys).union((new.siteEngines ?? [:]).keys)
        for list in SiteEngineList.all where old.siteEngineLists?[list.id] != new.siteEngineLists?[list.id] { sites.formUnion(list.sites) }
        return sites.sorted().compactMap { site in
            let before = rule(forHost: site, preferences: old) ?? old.preferredEngine
            let after = rule(forHost: site, preferences: new) ?? new.preferredEngine
            return before == after ? nil : (site, before, after)
        }
    }
}

/// A ready-made list of sites that work best on one engine, which the person assigns as a whole.
struct SiteEngineList: Identifiable, Sendable {
    let id: String
    let title: String
    let symbol: String
    /// Which engine suits these sites, and why; shown as a hint, never applied by itself.
    let suggested: BrowserEngine
    let reason: String
    let sites: [String]

    /// The big names only: a list is a quick choice for what most people use, not a directory. The person's own sites
    /// (Settings ▸ Engine by Site ▸ Your Sites, or a site's card) cover the rest.
    static let all: [SiteEngineList] = [
        SiteEngineList(id: "social", title: "Social", symbol: "bubble.left.and.bubble.right", suggested: .webkit,
                       reason: "Their videos use H.264, which Chromium here can’t play.",
                       sites: ["x.com", "twitter.com", "instagram.com", "facebook.com", "threads.com", "threads.net", "tiktok.com",
                               "linkedin.com", "reddit.com", "bsky.app", "pinterest.com", "tumblr.com", "snapchat.com", "mastodon.social"]),
        SiteEngineList(id: "video", title: "Movies & TV", symbol: "film", suggested: .webkit,
                       reason: "Protected video (DRM) and H.264 streams play only in WebKit.",
                       sites: ["youtube.com", "youtu.be", "netflix.com", "primevideo.com", "disneyplus.com", "max.com", "hbomax.com",
                               "hulu.com", "tv.apple.com", "paramountplus.com", "peacocktv.com", "crunchyroll.com", "twitch.tv",
                               "vimeo.com", "dailymotion.com", "plex.tv", "mubi.com", "dazn.com", "skyshowtime.com", "viaplay.com",
                               "viaplay.se", "svtplay.se", "tv4play.se", "tv.nrk.no", "bbc.co.uk"]),
        SiteEngineList(id: "music", title: "Music", symbol: "music.note", suggested: .webkit,
                       reason: "Streaming services protect their audio, which needs WebKit.",
                       sites: ["spotify.com", "music.apple.com", "tidal.com", "deezer.com", "soundcloud.com", "music.amazon.com",
                               "pandora.com", "bandcamp.com"]),
        SiteEngineList(id: "calls", title: "Video Calls", symbol: "video", suggested: .chromium,
                       reason: "Call sites test against Chrome first.",
                       sites: ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "whereby.com", "discord.com",
                               "webex.com", "around.co", "slack.com"]),
        SiteEngineList(id: "google", title: "Google", symbol: "globe", suggested: .chromium,
                       reason: "Google builds its apps for Chrome first.",
                       sites: ["google.com", "gmail.com", "googleusercontent.com", "gstatic.com"]),
        SiteEngineList(id: "shopping", title: "Shopping & Banking", symbol: "creditcard", suggested: .webkit,
                       reason: "Apple Passwords fill here.",
                       sites: ["amazon.com", "ebay.com", "etsy.com", "paypal.com", "apple.com", "shopify.com", "stripe.com", "klarna.com"]),
    ]

    /// Each listed site and the lists it is in, for the rule lookup: a host is matched label by label, never by scanning.
    static let index: [String: [String]] = all.reduce(into: [:]) { index, list in
        for site in list.sites { index[site, default: []].append(list.id) }
    }

    /// The lists' sites that contain `text` (a site or part of one), each with its list: for the search in Settings.
    static func sites(matching text: String) -> [(site: String, list: SiteEngineList)] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return [] }
        return all.flatMap { list in list.sites.filter { $0.contains(query) }.map { ($0, list) } }
    }
}
