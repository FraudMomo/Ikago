#if DEBUG
import AppKit

/// View Source (`PageSource`): the tab beside the page shows the source as received (not the page as scripts changed
/// it), runs none of it, and typed `view-source:` addresses work. Runs on the engine in front; the fixture is
/// `source.html` at `base`, whose script retitles the page and adds a paragraph.
@MainActor
enum ViewSourceChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ label: String) {
            print("IKTEST viewsource \(value ? "PASS" : "FAIL") \(label)")
            if !value { failures += 1 }
        }
        defer { print("IKTEST viewsourcechecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)") }
        func wait(_ seconds: Double, _ condition: () async -> Bool) async -> Bool {
            for _ in 0..<Int(seconds * 10) { if await condition() { return true }; try? await Task.sleep(for: .milliseconds(100)) }
            return await condition()
        }
        let state = browser.state

        // The parts that need no page.
        let resolved = try? AddressResolver.resolve("view-source:example.com/a", engine: .duckduckgo)
        check(resolved == "view-source:https://example.com/a" && AddressResolver.isPageURL(resolved ?? ""), "a typed view-source: address resolves to the page's source")
        check((try? AddressResolver.resolve("view-source:file:///etc/hosts", engine: .duckduckgo)) == nil
              && PageSource.page(of: "view-source:javascript:alert(1)") == nil, "only web pages have a source view")
        let kinds = PageSource.tokens(#"<a href="x">t</a><!--c--><script>if (a<b) x()</script>"#).map(\.kind)
        check(kinds.contains(.attribute) && kinds.contains(.string) && kinds.contains(.comment)
              && PageSource.tokens("<script>if (a<b) x()</script>").filter { $0.kind == .tag }.count == 4, "tags, attributes, strings and comments are colored; scripts stay text")
        let document = PageSource.document("<img src=x onerror=alert(1)>\"&", url: "https://a.test/\"><b>")
        check(!document.contains("<img") && document.contains("&lt;img") && document.contains("default-src 'none'") && !document.contains("<b>"),
              "the source and its address are escaped, under a policy that runs nothing")

        // From a page: the source as received, beside it.
        let url = base + "/source.html"
        guard let source = state.newTab(url: url) else { return check(false, "the fixture opens") }
        check(await wait(10) { state.tab(source.id)?.title == "script-ran" }, "the fixture's script ran on the page")
        let engine = browser.activeController?.page?.engine
        browser.viewPageSource(nil)
        check(await wait(10) { state.activeTab?.url == "view-source:" + url }, "View Source opens a tab at view-source: and the page")
        let viewer = state.activeTab
        let ids = state.sidebarOrder.map(\.id)
        check(viewer.flatMap { ids.firstIndex(of: $0.id) } == ids.firstIndex(of: source.id).map { $0 + 1 }, "it opens beside the page")
        func text() async -> String { (try? await browser.activeController?.page?.evaluate("document.body.innerText") as? String) ?? "" }
        check(await wait(10) { await text().contains("source-body-marker &amp; more") }, "it shows the markup as received, entities and all (\(engine?.rawValue ?? "?"))")
        let shown = await text()
        check(shown.contains("source-comment-marker") && shown.contains("<title>Source fixture</title>") && !shown.contains("<p id=\"added\">"),
              "comments are there, the title as sent, and nothing the script changed")
        check(state.activeTab?.title != "script-ran" && browser.activeController?.page?.engine == engine, "the source's script didn't run")
        check(!state.history.contains { $0.url.hasPrefix("view-source:") }, "source views stay out of history")

        // Typed, with nothing captured: fetched again.
        browser.activeController?.load("view-source:" + url + "?again")
        check(await wait(10) { await text().contains("source-body-marker") }, "a typed view-source: address loads the page's source")
        if let viewer { state.closeTab(viewer.id) }
        state.closeTab(source.id)
    }
}
#endif
