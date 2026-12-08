#if DEBUG
import AppKit

/// Live folders: the readers of outside data (RSS, Atom, dates, GitHub's answer, feed discovery) on good and hostile input,
/// then folders filled from local fixtures: unread dots, opening an item, a refresh that adds and drops items, the person's
/// own items staying, the saved session (old sessions too), the sealed GitHub token, and what the sidebars draw.
/// Never the real network: feeds come from the fixture server, and GitHub's address is pointed at it.
@MainActor
enum LiveFolderChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST livefolder \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let state = browser.state, original = state.snapshot()
        defer { state.apply(original) }
        let originalGitHub = GitHubSearch.base
        defer { GitHubSearch.base = originalGitHub; GitHubAccess.remove() }

        dates(check)
        feeds(check)
        gitHub(check)
        sources(check)
        await discovery(base: base, check)
        await folders(browser, base: base, check)
        await gitHubFolder(state, base: base, check)
        sessions(state, check)
        print("IKTEST livefolderchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }

    private static func settle(_ ms: Int = 600) async { try? await Task.sleep(for: .milliseconds(ms)) }
    private static let page = URL(string: "http://127.0.0.1:1/live/")!

    // MARK: Readers

    private static func dates(_ check: (Bool, String) -> Void) {
        func seconds(_ text: String) -> Int? { LiveFeedDate.parse(text).map { Int($0.timeIntervalSince1970) } }
        check(seconds("Wed, 01 May 2024 12:30:00 +0200") == 1_714_559_400, "an RFC 822 date with a numeric zone")
        check(seconds("Sun, 06 Nov 1994 08:49:37 GMT") == 784_111_777, "an RFC 822 date in GMT")
        check(seconds("Wed, 01 May 2024 03:00:00 EST") == 1_714_550_400, "a zone name is read")
        check(seconds("2024-05-01T10:30:00Z") == 1_714_559_400, "an ISO 8601 date")
        check(seconds("2024-05-01T12:30:00+02:00") == 1_714_559_400, "an ISO 8601 date with an offset")
        check(seconds("2024-05-01T10:30:00.750Z") == 1_714_559_400, "an ISO 8601 date with a fraction")
        check(seconds("2024-05-01") == 1_714_521_600, "a date without a time")
        for junk in ["", "T", "-", "Z", "2024-13-45", "2024-02-30T25:61:61Z", "99999999999999999999-01-01", "9999-99-99T99:99:99Z",
                     "Wed, 99 May 2024 12:30:00 +0200", "Wed, 01 Foo 2024 12:30:00", "1e300", String(repeating: "9", count: 5000),
                     "2024-05-01T10:30:00+99999999999999999999", "٢٠٢٤-٠٥-٠١", "Wed, 01 May 99999999999 12:30:00", "\u{0}\u{0}"] {
            check(LiveFeedDate.parse(junk) == nil || junk == "", "\"\(junk.prefix(24))\" is no date, and no crash")
        }
    }

    private static func feeds(_ check: (Bool, String) -> Void) {
        let rss = Data("""
            <?xml version="1.0"?><rss version="2.0"><channel><title>T</title>
            <item><title>One</title><link>/a/1</link><guid>g1</guid><pubDate>Wed, 01 May 2024 12:30:00 +0200</pubDate></item>
            <item><title>Two <![CDATA[& more]]></title><link>https://other.test/2</link></item>
            <item><title>No link</title></item>
            <item><title>Script</title><link>javascript:alert(1)</link></item>
            <item><link>https://other.test/untitled</link><pubDate>garbage 99999999999999999999</pubDate></item>
            </channel></rss>
            """.utf8)
        let items = LiveFeedParser.parse(rss, base: URL(string: "https://site.test/feed.xml")!) ?? []
        check(items.count == 3 && items[0].url == "https://site.test/a/1" && items[0].id == "g1" && items[0].date != nil, "RSS items: a relative link is made absolute, the guid is the id")
        check(items.count == 3 && items[1].id == "https://other.test/2" && items[1].title.contains("& more"), "RSS items without a guid use their link; CDATA is read")
        check(items.count == 3 && items[2].title == "https://other.test/untitled" && items[2].date == nil, "an item without a title shows its address, a bad date is none")
        check(!items.contains { $0.url.hasPrefix("javascript") }, "items without a web link are left out")

        let atom = Data("""
            <feed xmlns="http://www.w3.org/2005/Atom"><title>A</title>
            <entry><title>E1</title><id>tag:1</id><link rel="self" href="/self"/><link href="/e1"/><updated>2024-05-01T10:30:00Z</updated></entry>
            <entry><title>E2</title><id>tag:2</id><link rel="alternate" href="https://x.test/e2"/><source><title>Elsewhere</title></source></entry>
            </feed>
            """.utf8)
        let entries = LiveFeedParser.parse(atom, base: URL(string: "https://site.test/atom")!) ?? []
        check(entries.count == 2 && entries[0].url == "https://site.test/e1" && entries[0].id == "tag:1" && entries[1].title == "E2",
              "Atom entries: the alternate link, the id, a nested source's title ignored")

        check(LiveFeedParser.parse(Data("<html><head><title>x</title></head><body><p>hi</body></html>".utf8), base: page) == nil, "a web page is not a feed")
        check(LiveFeedParser.parse(Data(), base: page) == nil && LiveFeedParser.parse(Data([0xFF, 0xFE, 0x00, 0x3C]), base: page) == nil, "empty and binary data are not feeds")
        let cut = LiveFeedParser.parse(Data("<rss><channel><item><title>A</title><link>https://a.test/</link></item><item><title>B</tit".utf8), base: page)
        check(cut?.count == 1, "a feed cut off part-way gives the items before the break (\(cut?.count ?? -1))")
        let deep = Data((String(repeating: "<a>", count: 6000) + "<item><link>https://a.test/</link></item>").utf8)
        _ = LiveFeedParser.parse(Data("<rss>".utf8) + deep, base: page)
        check(true, "6000 levels of nesting end without a crash")
        var many = "<rss><channel>"
        for number in 0..<500 { many += "<item><title>\(number)</title><link>https://a.test/\(number)</link></item>" }
        check((LiveFeedParser.parse(Data((many + "</channel></rss>").utf8), base: page)?.count ?? 0) <= LiveFeedParser.maxEntries, "no more than \(LiveFeedParser.maxEntries) entries are read")
        let long = String(repeating: "x", count: 100_000)
        let big = LiveFeedParser.parse(Data("<rss><item><title>\(long)</title><link>https://a.test/\(long)</link></item></rss>".utf8), base: page)
        check(big?.first.map { $0.title.count <= LiveItem.maxTitle } ?? true, "a title of 100 000 characters is cut")
        check(LiveFeedParser.parse(Data(count: LiveFeedParser.maxBytes + 1), base: page) == nil, "a feed past the size limit is refused")
        let bomb = Data(("<?xml version=\"1.0\"?><!DOCTYPE rss [<!ENTITY a \"aaaaaaaaaa\"><!ENTITY b \"&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;\"><!ENTITY c \"&b;&b;&b;&b;&b;&b;&b;&b;&b;&b;\">]>"
                         + "<rss><item><title>&c;&c;&c;&c;&c;&c;&c;&c;</title><link>https://a.test/</link></item></rss>").utf8)
        _ = LiveFeedParser.parse(bomb, base: page)
        check(true, "nested entities end without a crash")
    }

    private static func gitHub(_ check: (Bool, String) -> Void) {
        let answer = Data(#"""
            {"total_count":3,"items":[
             {"number":12,"title":"Fix","html_url":"https://github.com/o/r/pull/12","repository_url":"https://api.github.com/repos/o/r","updated_at":"2024-05-01T10:30:00Z"},
             {"number":1e300,"title":"Huge number","html_url":"https://github.com/o/r/pull/13","repository_url":"https://api.github.com/repos/o/r","updated_at":"99999999999999999999"},
             {"title":"No link"}, {"html_url":"https://github.com/o/r/pull/14"}, 7, null, {"html_url":"javascript:1","title":"x"}]}
            """#.utf8)
        let items = GitHubSearch.parse(answer) ?? []
        check(items.count == 2 && items[0].title == "Fix · o/r#12" && items[0].id == "https://github.com/o/r/pull/12" && items[0].date != nil,
              "GitHub items: title, repository and number, link as id")
        check(items.count == 2 && items[1].title == "Huge number" && items[1].date == nil, "a number past an integer and a bad date leave the item without them")
        check(GitHubSearch.parse(Data("[]".utf8)) == nil && GitHubSearch.parse(Data(#"{"items":5}"#.utf8)) == nil && GitHubSearch.parse(Data("junk".utf8)) == nil,
              "an answer that isn't a search result is nil")
        let queries = LiveSource.Kind.allCases.compactMap { GitHubSearch.query(for: $0, user: "octocat") }
        check(queries == ["is:pr is:open author:octocat", "is:pr is:open review-requested:octocat", "is:issue is:open assignee:octocat"], "the three searches")

        GitHubSearch.base = URL(string: "https://api.github.com")!
        let request = GitHubSearch.request(for: .githubReviews, user: "octocat", token: "secret-token")
        check(request?.value(forHTTPHeaderField: "Authorization") == "Bearer secret-token" && request?.url?.host == "api.github.com"
              && request?.url?.path == "/search/issues", "the token goes to api.github.com")
        check(GitHubSearch.request(for: .githubReviews, user: "octocat", token: nil)?.value(forHTTPHeaderField: "Authorization") == nil, "no token, no header")
        for other in ["https://evil.test/search/issues", "http://api.github.com/search/issues", "https://api.github.com.evil.test/x", "https://api.github.com:8443/x"] {
            check(!GitHubSearch.sendsToken(to: URL(string: other)!), "the token is not sent to \(other)")
        }
        check(GitHubSearch.request(for: .feed, user: "octocat", token: nil) == nil, "a feed is not a GitHub search")
    }

    private static func sources(_ check: (Bool, String) -> Void) {
        check(LiveSource.feedAddress("example.com/feed") == "https://example.com/feed" && LiveSource.feedAddress(" http://a.test/x.xml ") == "http://a.test/x.xml", "a feed address as typed")
        for bad in ["", "   ", "a b.com", "file:///etc/passwd", "ftp://a.test/x", "javascript:alert(1)", "https://", String(repeating: "a", count: 3000)] {
            check(LiveSource.feedAddress(bad) == nil, "\"\(bad.prefix(20))\" is no feed address")
        }
        check(LiveSource.gitHubUser("@octocat") == "octocat" && LiveSource.gitHubUser("a-b-1") == "a-b-1", "a GitHub user name as typed")
        for bad in ["", "a b", "a&q=b", "a/b", String(repeating: "a", count: 40), "é", "a:b"] {
            check(LiveSource.gitHubUser(bad) == nil, "\"\(bad.prefix(20))\" is no GitHub user name")
        }
        check(LiveFolderFetcher.sorted([LiveItem(id: "a", title: "", url: "", date: nil), LiveItem(id: "b", title: "", url: "", date: Date(timeIntervalSince1970: 5)),
                                        LiveItem(id: "c", title: "", url: "", date: Date(timeIntervalSince1970: 9)), LiveItem(id: "b", title: "", url: "", date: nil)]).map(\.id) == ["c", "b", "a"],
              "items come newest first, undated last, duplicates dropped")
        let many = (0..<80).map { LiveItem(id: "\($0)", title: "", url: "", date: Date(timeIntervalSince1970: Double($0))) }
        check(LiveFolderFetcher.sorted(many).count == LiveSource.maxItems, "a folder holds at most \(LiveSource.maxItems) items")
        check(LiveFolderRuntime.interval == .seconds(900), "folders refresh every 15 minutes")
    }

    private static func discovery(base: String, _ check: (Bool, String) -> Void) async {
        let site = URL(string: base + "/site.html")!
        let html = (try? Data(contentsOf: URL(string: base + "/site.html")!)) ?? Data()
        check(LiveFeedDiscovery.feedURL(inHTML: html, page: site)?.absoluteString == base + "/feed-a.xml", "a page's alternate link names its feed, relative to the page")
        let plain = (try? Data(contentsOf: URL(string: base + "/site-plain.html")!)) ?? Data()
        check(!plain.isEmpty && LiveFeedDiscovery.feedURL(inHTML: plain, page: site) == nil, "a page without a feed link finds none")
        let cases: [(String, String?)] = [
            (#"<link rel="alternate" type="application/atom+xml" href="/a.xml">"#, "https://x.test/a.xml"),
            ("<link href='/s.xml' type='application/rss+xml' rel='alternate'>", "https://x.test/s.xml"),
            (#"<link rel="alternate" type="application/rss+xml" href="/q?a=1&amp;b=2">"#, "https://x.test/q?a=1&b=2"),
            (#"<link rel="alternate" type="text/html" href="/other">"#, nil), (#"<link rel="stylesheet" type="application/rss+xml" href="/x">"#, nil),
            (#"<linkage rel="alternate" type="application/rss+xml" href="/x">"#, nil), (#"<link rel="alternate" type="application/rss+xml" href="javascript:1">"#, nil),
            (#"<link rel="alternate" type="application/rss+xml""#, nil), ("<link <link <link = = =", nil), ("", nil),
        ]
        for (html, expected) in cases {
            check(LiveFeedDiscovery.feedURL(inHTML: Data(html.utf8), page: URL(string: "https://x.test/p")!)?.absoluteString == expected, "discovery in \(html.prefix(48))")
        }
        _ = LiveFeedDiscovery.feedURL(inHTML: Data(String(repeating: "<link ", count: 100_000).utf8), page: page)
        _ = LiveFeedDiscovery.feedURL(inHTML: Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 37) }), page: page)
        check(true, "a page of thousands of broken link tags and binary noise end without a crash")
    }

    // MARK: Folders

    private static func folders(_ browser: BrowserWindowController, base: String, _ check: (Bool, String) -> Void) async {
        let state = browser.state
        // Only this folder in the list, so the sidebar draws its header whatever an earlier suite left (the list builds visible rows).
        state.folders = []
        state.tabs = state.tabs.filter { $0.id == state.activeTabID }
        state.setSpaceGroupsHidden(false)
        state.sidebarVisible = true
        state.browserPreferences.sidebarCompact = nil
        LayoutSwitch.set(tabs: false, state: state)

        // A site's address: the folder finds its feed, and keeps the feed's address.
        let folder = state.createLiveFolder(LiveSource(kind: .feed, target: base + "/site.html"))
        await state.refreshLiveFolder(folder.id)
        func current() -> TabFolder? { state.folders.first { $0.id == folder.id } }
        func items() -> [TabItem] { state.tabs.filter { $0.folderID == folder.id } }
        check(current()?.live?.target == base + "/feed-a.xml" && current()?.live?.kind == .feed, "a site's address becomes its feed's address")
        check(current()?.name == "127.0.0.1" && state.liveFolders.errors[folder.id] == nil && state.liveFolders.timer != nil, "the folder is named for the site, has no error, and refreshes on a timer")
        check(items().map(\.title) == ["Third post", "Second & post", "First post"], "items come newest first, titled from their entries (\(items().map(\.title)))")
        check(items().allSatisfy { $0.isHibernating && !$0.hasLivePage && $0.url.hasPrefix(base + "/post-") }, "every item is an unloaded tab, its link resolved against the feed")
        check(items().allSatisfy { $0.attention == .dot && $0.liveItem?.unread == true && !$0.showsSleeping } && state.unreadCount(in: current()!) == 3, "all three are unread, and not drawn as sleeping")
        await settle()
        check(LayoutChecks.isPresent("live-unread-\(folder.id)"), "the full sidebar's header shows the unread count")
        state.browserPreferences.sidebarCompact = true
        await settle(900)
        check(LayoutChecks.isPresent("live-unread-\(folder.id)"), "the icon sidebar's tile shows the unread count")
        state.browserPreferences.sidebarCompact = nil

        let second = items()[1]
        state.select(second.id)
        check(second.attention == .none && state.unreadCount(in: current()!) == 2 && second.liveItem?.kept == true, "choosing an item reads it and keeps it")
        let third = items()[0], first = items()[2]

        // A refresh with a new entry, and without two of the old ones.
        guard let fetch = try? await LiveFolderFetcher.fetch(LiveSource(kind: .feed, target: base + "/feed-b.xml"), token: nil, blocksHTTP: { _ in false }) else {
            check(false, "feed-b.xml could not be fetched"); return
        }
        state.mergeLiveItems(fetch, into: folder.id)
        check(items().map(\.title) == ["Fourth post", "Third post", "Second & post"], "a refresh adds the new entry on top and drops the unopened one that went, but not the opened one (\(items().map(\.title)))")
        check(items()[0].attention == .dot && items()[0].isHibernating && items()[1] === third && third.attention == .dot && !state.tabs.contains { $0.id == first.id },
              "the new item is unread and unloaded, an item that was already there keeps its place and dot")
        check(current()?.live?.seen?.first == items()[0].liveItem?.id && (current()?.live?.seen ?? []).count == 4, "the folder remembers every item it brought in")

        // Taking an item out keeps it as an ordinary tab, and it isn't brought back.
        state.moveToFolder(third.id, folderID: nil)
        check(third.liveItem == nil && third.attention == .none && third.folderID == nil, "a tab taken out of the folder is an ordinary tab")
        guard let again = try? await LiveFolderFetcher.fetch(LiveSource(kind: .feed, target: base + "/feed-b.xml"), token: nil, blocksHTTP: { _ in false }) else { return }
        state.mergeLiveItems(again, into: folder.id)
        check(items().count == 2 && state.tabs.contains { $0.id == third.id } && items().filter { $0.liveItem?.id == third.url }.isEmpty,
              "a refresh doesn't bring a taken-out item back")
        state.mergeLiveItems(again, into: folder.id)
        check(items().count == 2, "refreshing twice with the same entries changes nothing")

        // Edit Source: another source replaces the unopened items.
        state.setLiveSource(folder.id, to: LiveSource(kind: .feed, target: base + "/atom.xml"))
        await state.refreshLiveFolder(folder.id)
        check(items().map(\.title).contains("Atom two") && items().contains { $0.liveItem?.kept != true && $0.title == "Atom one" }
              && !items().contains { $0.title == "Fourth post" } && items().contains { $0.title == "Second & post" },
              "Edit Source swaps the unopened items for the new source's and keeps an opened one (\(items().map(\.title)))")

        // A failing source: the items stay, the warning shows with its reason.
        state.setLiveSource(folder.id, to: LiveSource(kind: .feed, target: base + "/missing.xml"))
        await state.refreshLiveFolder(folder.id)
        await settle()
        check(state.liveFolders.errors[folder.id] != nil && state.liveFolders.help(for: folder.id).contains("Couldn’t refresh"), "a source that fails sets the folder's warning: \(state.liveFolders.errors[folder.id] ?? "none")")
        check(LayoutChecks.isPresent("live-warning-\(folder.id)"), "the header shows the warning")
        state.setLiveSource(folder.id, to: LiveSource(kind: .feed, target: base + "/site-plain.html"))
        await state.refreshLiveFolder(folder.id)
        await settle()
        check(state.liveFolders.errors[folder.id]?.contains("No feed") == true, "a page without a feed says so")

        // Convert to a regular folder.
        state.convertLiveFolder(folder.id)
        check(current()?.live == nil && items().allSatisfy { $0.liveItem == nil && $0.attention == .none } && state.unreadCount(in: current()!) == 0, "Convert to Regular Folder leaves ordinary tabs and no marks")
        let before = items().count
        await state.refreshLiveFolder(folder.id)
        check(items().count == before, "a regular folder is not refreshed")

        // The sheet's own rules.
        var draft = LiveFolderDraft()
        check(!draft.canSave, "the sheet can't save without a source")
        draft.feed = "example.com/feed"
        check(draft.canSave && draft.source?.target == "https://example.com/feed", "a feed typed without https:// is saved with it")
        draft.kind = .githubReviews; draft.user = "octocat"; draft.token = "has space"
        check(!draft.canSave, "a token with a space can't be saved")
        draft.token = "ghp_example"
        check(draft.canSave && draft.source == LiveSource(kind: .githubReviews, target: "octocat"), "a GitHub source needs a user name")
        browser.newLiveFolder()
        check(browser.chrome.liveFolderSheet != nil, "New Live Folder opens its sheet")
        browser.chrome.liveFolderSheet = nil
    }

    private static func gitHubFolder(_ state: BrowserState, base: String, _ check: (Bool, String) -> Void) async {
        GitHubSearch.base = URL(string: base + "/github-a")!
        let folder = state.createLiveFolder(LiveSource(kind: .githubReviews, target: "octocat"))
        await state.refreshLiveFolder(folder.id)
        func items() -> [TabItem] { state.tabs.filter { $0.folderID == folder.id } }
        check(state.folders.first { $0.id == folder.id }?.name == "Review Requests", "a GitHub folder is named for what it shows")
        check(items().map(\.title) == ["Fix the sidebar · octo/ikago#12", "Add feeds · octo/other#7"] && items().allSatisfy { $0.attention == .dot && $0.isHibernating },
              "GitHub's answer fills the folder with unread, unloaded items (\(items().map(\.title)))")
        GitHubSearch.base = URL(string: base + "/github-b")!
        await state.refreshLiveFolder(folder.id)
        check(items().first?.title == "Newer pull request · octo/ikago#13" && items().count == 2 && state.unreadCount(in: state.folders.first { $0.id == folder.id }!) == 2,
              "a refresh brings the newer pull request, and drops the one that went (\(items().map(\.title)))")

        // The token: sealed on disk, readable back, never in the session.
        let token = "ghp_" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        check(GitHubAccess.save(token) && GitHubAccess.token == token && GitHubAccess.hasToken, "a token is kept and read back")
        let file = SessionStore.standard.directory.appending(path: "github.sealed")
        let raw = (try? Data(contentsOf: file)) ?? Data()
        check(SealedStorage.isSealed(raw) && raw.range(of: Data(token.utf8)) == nil, "the token is sealed on disk, not readable in the file")
        let session = (try? JSONEncoder().encode(state.snapshot())) ?? Data()
        check(!session.isEmpty && session.range(of: Data(token.utf8)) == nil, "the token is not in the session")
        check(!GitHubAccess.save("has space") && GitHubAccess.token == token && !GitHubAccess.save(String(repeating: "a", count: 600)), "a token that can't be one is refused, and the saved one stays")
        GitHubAccess.remove()
        check(!GitHubAccess.hasToken && !FileManager.default.fileExists(atPath: file.path), "Remove Token deletes it")
        state.convertLiveFolder(folder.id)
    }

    // MARK: Windowshots

    /// Three live folders filled from the fixtures: a feed with one item read, a GitHub folder, and one whose source fails.
    static func demo(_ browser: BrowserWindowController, base: String) async {
        let state = browser.state
        GitHubSearch.base = URL(string: base + "/github-a")!
        let feed = state.createLiveFolder(LiveSource(kind: .feed, target: base + "/feed-a.xml"))
        let github = state.createLiveFolder(LiveSource(kind: .githubReviews, target: "octocat"))
        let failing = state.createLiveFolder(LiveSource(kind: .feed, target: base + "/missing.xml"))
        for id in [feed.id, github.id, failing.id] { await state.refreshLiveFolder(id) }
        state.renameFolder(feed.id, to: "Fixture feed")
        state.renameFolder(failing.id, to: "Broken feed")
        if let read = state.tabs.first(where: { $0.folderID == feed.id }) { state.select(read.id) }
        state.sidebarVisible = true
    }

    static func sheet(_ browser: BrowserWindowController, edit: Bool) {
        if edit, let folder = browser.state.folders.first(where: { $0.live?.kind.isGitHub == true }) { browser.editLiveSource(folder.id) }
        else { browser.newLiveFolder() }
    }

    // MARK: Session

    private static func sessions(_ state: BrowserState, _ check: (Bool, String) -> Void) {
        let space = state.activeSpaceID
        var folder = TabFolder(name: "Live", spaceID: space)
        folder.live = LiveSource(kind: .githubAuthored, target: "octocat", seen: ["a", "b"])
        state.folders = [folder]
        let unread = TabItem(url: "https://a.test/1", title: "One", spaceID: space, folderID: folder.id)
        unread.liveItem = LiveItemMark(id: "a", unread: true)
        let kept = TabItem(url: "https://a.test/2", title: "Two", spaceID: space, folderID: folder.id)
        kept.liveItem = LiveItemMark(id: "b", kept: true)
        let plain = TabItem(url: "https://a.test/3", title: "Three", spaceID: space)
        state.tabs = [unread, kept, plain]
        state.activeTabID = plain.id
        let saved = state.snapshot()
        let decoded = (try? JSONDecoder().decode(Session.self, from: JSONEncoder().encode(saved))) ?? Session()
        check(decoded == saved && decoded.folders?.first?.live == folder.live, "a live folder's source round-trips through the saved session")

        let other = BrowserState(store: SessionStore(directory: FileManager.default.temporaryDirectory.appending(path: "IkagoLive-\(UUID())")))
        other.apply(decoded)
        let restored = other.tabs.first { $0.id == unread.id }, restoredKept = other.tabs.first { $0.id == kept.id }
        check(other.folders.first?.live == folder.live && restored?.liveItem == LiveItemMark(id: "a", unread: true) && restoredKept?.liveItem?.kept == true, "the source, the unread dot and the kept mark come back")
        check(restored?.attention == .dot && other.unreadCount(in: other.folders[0]) == 1, "the restored item is still unread")

        let old = Data(#"""
            {"tabs":[{"id":"t1","url":"https://a.test/","title":"A","pinned":false,"folder":"f1"}],"active":"t1","closed":[],"history":[],
             "theme":"mist","search":"duckduckgo","sidebar":true,"folders":[{"id":"f1","name":"Old","spaceID":"00000000-0000-0000-0000-000000000001","isOpen":true}]}
            """#.utf8)
        let loaded = (try? JSONDecoder().decode(Session.self, from: old))?.repaired()
        let older = BrowserState(store: SessionStore(directory: FileManager.default.temporaryDirectory.appending(path: "IkagoLive-\(UUID())")))
        if let loaded { older.apply(loaded) }
        check(loaded != nil && older.folders.first?.live == nil && older.tabs.first?.liveItem == nil && older.folders.first?.name == "Old", "a session from before live folders loads as plain folders")

        var hostile = saved
        hostile.folders?[0].live?.target = String(repeating: "a", count: 5000)
        hostile.tabs[0].live = LiveItemMark(id: String(repeating: "b", count: 5000))
        let repaired = hostile.repaired()
        check(repaired.folders?[0].live == nil && repaired.tabs[0].live == nil && (try? hostile.validate()) == nil && (try? saved.validate()) != nil, "a damaged live source or mark is dropped on load and refused on save")
        var crowded = saved
        crowded.folders?[0].live?.seen = (0..<1000).map(String.init)
        check(crowded.repaired().folders?[0].live?.seen?.count == LiveSource.maxSeen, "a remembered list is cut to its bound")
    }
}
#endif
