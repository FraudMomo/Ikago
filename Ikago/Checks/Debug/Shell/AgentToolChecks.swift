#if DEBUG
import AppKit

/// What the agent tools return on page shapes that cost agents turns: prose with links, text deep in an article, a long
/// page's map, lists, sortable tables, forms filled at once, names that live in a shadow root. Run by `AgentChecks`
/// on the agent's tab.
@MainActor
enum AgentToolChecks {
    @MainActor struct Session {
        let tab: String
        let page: WebTab
        let check: @MainActor (Bool, String) -> Void
        let call: @MainActor (String, [String: Any]) async -> (text: String, failed: Bool)
        let asks: @MainActor (String, [String: Any], String) async -> Void

        /// Replaces the page's body and returns the page script's fresh outline.
        func load(_ html: String) async -> String {
            let data = (try? JSONSerialization.data(withJSONObject: html, options: [.fragmentsAllowed])) ?? Data()
            _ = try? await page.callAsync("document.body.innerHTML = \(String(decoding: data, as: UTF8.self)); return true")
            return await call("outline", ["tab": tab]).text
        }

        func value(_ script: String) async -> String? {
            (try? await page.callAsync(script)).flatMap { $0 as? String }
        }
    }

    /// The ref of the first line that holds `text`, such as "e12".
    static func ref(in outline: String, _ text: String) -> String? {
        guard let line = outline.split(separator: "\n").first(where: { $0.contains(text) }),
              let open = line.firstIndex(of: "["), let close = line.firstIndex(of: "]"), open < close else { return nil }
        let inside = line[line.index(after: open)..<close]
        return String(inside.split(separator: " ")[0])
    }

    static func run(_ s: Session) async {
        await prose(s)
        await mapAndFind(s)
        await lists(s)
        await tables(s)
        await choices(s)
        await fill(s)
    }

    private static let article = """
        <header><a href="/">Home</a></header><main><h1>Browsers</h1>
        <p>A web browser is an <a href="/app">application</a> for accessing <a href="/sites?x=1#top">websites</a> on the <b>internet</b>, in many forms.</p>
        <a href="/pricing?plan=1#x">Pricing</a> <a href="https://other.example/a/b?q=1">Elsewhere</a> <a href="/acct" title="A long tooltip sentence nobody reads">Create account</a>
        <h2>History</h2><p id="hist">The first kettle shoals were charted in 1887 by Vasquez-Holm during the long survey.</p>
        <h3>Early days</h3><p>Early surveys used paper maps only.</p>
        <h2>Later</h2><p>Later surveys used satellites.</p>
        <div style="height:5000px"></div>
        <h2>Far away</h2><p>Far paragraph one with <a href="/far1">a far link</a> inside.</p>
        <a href="/far2">Far link two</a><a href="/far3">Far link three</a><button>Far button</button></main>
        """

    private static func prose(_ s: Session) async {
        let outline = await s.load(article)
        s.check(outline.contains("text \"A web browser is an [") && outline.contains(" application] for accessing [") && outline.contains(" on the internet, in many forms."),
                "a paragraph with inline links is one line with the links as inline refs")
        s.check(!outline.contains("link \"application\"") && !outline.contains("link \"websites\""), "its links aren't listed again")
        s.check(outline.contains("link \"Pricing\" → /pricing\n") && !outline.contains("plan=1") && outline.contains("→ other.example/a/b\n"),
                "a link's address drops its query and fragment and keeps the host of another site")
        s.check(outline.contains("link \"Create account\"") && !outline.contains("tooltip"), "a link is named by its words before its tooltip")
        let long = await s.load("<p>" + (0..<40).map { "word <a href=\"/w\($0)\">link \($0)</a>" }.joined(separator: " ") + "</p>")
        s.check(long.contains("…\" +") && long.contains(" links\n") || long.hasSuffix(" links"), "a long paragraph is clipped, with a count of the links beyond the clip")
        let hiddenLabel = await s.load("<p>Shown words</p><span style=\"position:absolute;width:1px;height:1px;overflow:hidden\">Visually hidden label</span>")
        s.check(hiddenLabel.contains("Shown words") && !hiddenLabel.contains("Visually hidden"), "text hidden for screens only isn't listed")
        let mixed = await s.load("<span>Hello <p>Block text</p></span>")
        s.check(mixed.contains("text \"Hello\"") && mixed.contains("text \"Block text\""), "text beside a block inside one element is kept")
    }

    private static func mapAndFind(_ s: Session) async {
        let outline = await s.load(article)
        s.check(outline.contains("] heading2 \"Far away\" (2 links, 1 paragraph)") && outline.contains("button \"Far button\""),
                "off screen, a heading keeps its ref and counts what it holds; buttons stay")
        s.check(!outline.contains("Far link two") && !outline.contains("a far link"), "off screen, links and text are left out")
        let all = await s.call("outline", ["tab": s.tab, "all": true]).text
        s.check(all.contains("link \"Far link two\"") && all.contains("text \"Far paragraph one with [e"), "outline with all lists everything")

        let found = await s.call("find", ["tab": s.tab, "query": "charted 1887"]).text
        s.check(found.contains("text \"") && found.contains("Vasquez-Holm") && found.contains("(in [") && found.contains("heading2 \"History\""),
                "find matches text and says which section it is in: \(found)")
        if let block = ref(in: found, "charted") {
            s.check(await s.call("read", ["tab": s.tab, "ref": block]).text.contains("Vasquez-Holm"), "the ref of a text match reads that block")
        } else { s.check(false, "a text match has a ref") }
        s.check((await s.call("find", ["tab": s.tab, "query": "far link two"]).text).contains("(off screen)"), "find marks matches off screen")
        let withLink = await s.call("find", ["tab": s.tab, "query": "far paragraph"]).text
        s.check(withLink.contains("text \"Far paragraph one with a far link inside.\""), "find reads text through inline links")
        s.check((await s.call("find", ["tab": s.tab, "query": "zzzz nothing"]).text).hasPrefix("Nothing on the page matches"), "find says when nothing matches")

        if let history = ref(in: await s.call("find", ["tab": s.tab, "query": "history"]).text, "heading2 \"History\"") {
            let section = await s.call("read", ["tab": s.tab, "ref": history]).text
            s.check(section.contains("Vasquez-Holm") && section.contains("Early surveys") && !section.contains("satellites") && !section.contains("Far paragraph"),
                    "read with a heading's ref returns that section only: \(section.prefix(200))")
            let part = await s.call("outline", ["tab": s.tab, "ref": history]).text
            s.check(part.contains("Early days") && part.contains("Vasquez") && !part.contains("satellites"), "outline with a heading's ref lists that section")
        } else { s.check(false, "find lists a heading with its ref") }
        let cut = await s.call("read", ["tab": s.tab, "max": 200]).text
        s.check(cut.contains("To find something specific use find") && cut.contains("pass its ref"), "a long read says how to read less")

        _ = await s.load("<main>" + (0..<20).map { "<p>needle fact number \($0) here</p>" }.joined() + "</main>")
        let many = await s.call("find", ["tab": s.tab, "query": "needle fact"]).text
        s.check(many.split(separator: "\n").count == 16 && many.contains("… 5 more matches (add words to narrow)"), "find shows 15 matches, then how many more")
    }

    private static func lists(_ s: Session) async {
        let outline = await s.load("<main><ul>" + (0..<40).map { "<li><a href=\"/i/\($0)\">Item \($0)</a></li>" }.joined() + "</ul></main>")
        s.check(outline.contains("… 28 more items [e") && outline.split(separator: "\n").count < 24, "a long list of links is capped at 12 items")
        if let list = outline.split(separator: "\n").last(where: { $0.contains("more items") })?.split(separator: "[").last?.split(separator: "]").first {
            s.check(await s.call("outline", ["tab": s.tab, "ref": String(list)]).text.contains("Item 39"), "outline with the list's ref shows every item")
        } else { s.check(false, "the cap names the list's ref") }
    }

    private static func tables(_ s: Session) async {
        let script = "var th = this.parentElement; th.setAttribute('aria-sort', th.getAttribute('aria-sort') === 'ascending' ? 'descending' : 'ascending')"
        let outline = await s.load("<table><thead><tr><th aria-sort=\"none\"><button onclick=\"\(script)\">Revenue</button></th></tr></thead><tbody><tr><td>TX-1</td><td>Iberia</td><td><a href=\"/tx/1\">Open</a> now</td></tr></tbody></table>")
        s.check(!outline.contains("(sorted"), "an unsorted column header says nothing")
        s.check(outline.contains("row \"TX-1 | Iberia | [e") && outline.contains(" Open] now\""), "a table row is one line, its links as inline refs")
        guard let header = ref(in: outline, "button \"Revenue\"") else { return s.check(false, "the header button has a ref") }
        let first = await s.call("click", ["tab": s.tab, "ref": header]).text
        s.check(first.contains("button \"Revenue\" (sorted ascending)"), "the click's diff shows the column is sorted: \(first)")
        s.check((await s.call("click", ["tab": s.tab, "ref": header]).text).contains("(sorted descending)"), "and which way it went")
    }

    private static func choices(_ s: Session) async {
        let outline = await s.load("""
            <form onsubmit="event.preventDefault()"><label><input type="checkbox" id="news"> Send me news</label>
            <button id="go">Send</button></form> <button aria-pressed="true">Bold</button>
            <div id="host"></div>
            """)
        _ = try? await s.page.callAsync("""
            document.getElementById('host').attachShadow({ mode: 'open' }).innerHTML =
              '<span id="lbl">Compact mode</span><div role="switch" tabindex="0" aria-labelledby="lbl" aria-checked="false">x</div>'
            return true
            """)
        let again = await s.call("outline", ["tab": s.tab]).text
        s.check(again.contains("switch \"Compact mode\"") && again.contains("button \"Bold\" (pressed)"), "a switch in a shadow root is named by its aria-labelledby label; a pressed button says so")
        s.check((await s.call("find", ["tab": s.tab, "query": "compact mode"]).text).contains("switch \"Compact mode\""), "find looks inside open shadow roots")
        guard let news = ref(in: outline, "checkbox \"Send me news\""), let send = ref(in: outline, "button \"Send\"") else {
            return s.check(false, "the form's refs are found")
        }
        let ticked = await s.call("click", ["tab": s.tab, "ref": news])
        s.check(!ticked.failed && AgentActivity.shared.approvals.isEmpty, "ticking \"Send me news\" isn't consequential")
        await s.asks("click", ["tab": s.tab, "ref": send], "the Send button still asks first")
    }

    private static func fill(_ s: Session) async {
        let outline = await s.load("""
            <form id="f" onsubmit="event.preventDefault(); document.getElementById('res').textContent = 'Saved ' + this.n.value + ' ' + this.c.value + ' ' + this.t.checked">
            <label>Name <input name="n" id="n"></label>
            <label>Country <select name="c" id="c"><option value="us">United States</option><option value="pt">Portugal</option></select></label>
            <label><input type="checkbox" name="t" id="t"> Accept terms</label>
            <label>Password <input type="password" id="pw"></label>
            <button id="save">Save</button> <button type="button" id="del">Delete account</button></form><p id="res"></p>
            """)
        guard let name = ref(in: outline, "textbox \"Name\""), let country = ref(in: outline, "select \"Country\""),
              let terms = ref(in: outline, "checkbox \"Accept terms\""), let password = ref(in: outline, "password \"Password\""),
              let save = ref(in: outline, "button \"Save\""), let delete = ref(in: outline, "button \"Delete account\"") else {
            return s.check(false, "the form's refs are found")
        }
        let done = await s.call("fill", ["tab": s.tab, "fields": [["ref": name, "value": "Ada"], ["ref": country, "value": "Portugal"],
                                                                  ["ref": terms, "value": "true"]], "submit": save])
        s.check(!done.failed && done.text.contains("Saved Ada pt true") && done.text.split(separator: "\n").count < 8,
                "fill sets text, select and checkbox, clicks submit and returns one diff: \(done.text)")
        let refused = await s.call("fill", ["tab": s.tab, "fields": [["ref": name, "value": "Zed"], ["ref": password, "value": "secret"]]])
        s.check(refused.failed && refused.text.contains("Field \(password)") && refused.text.contains("Nothing was filled"),
                "a password field refuses the whole call and names the field: \(refused.text)")
        s.check(await s.value("return document.getElementById('n').value") == "Ada", "and nothing was changed")
        let missing = await s.call("fill", ["tab": s.tab, "fields": [["ref": name, "value": "Zed"], ["ref": country, "value": "Atlantis"]]])
        s.check(missing.failed && missing.text.contains("Field \(country)") && missing.text.contains("No option"), "an option that doesn't exist fails with the options")
        s.check(await s.value("return document.getElementById('n').value") == "Ada", "before anything is changed")
        let off = await s.call("fill", ["tab": s.tab, "fields": [["ref": terms, "value": "false"]]])
        s.check(!off.failed && !off.text.contains("failed"), "a checkbox can be turned off")
        await s.asks("fill", ["tab": s.tab, "fields": [["ref": name, "value": "Eve"]], "submit": delete], "a consequential submit button asks first")
        s.check(await s.value("return document.getElementById('n').value") == "Ada", "and denied, nothing is filled")
    }
}
#endif
