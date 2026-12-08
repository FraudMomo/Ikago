#if DEBUG
import AppKit

/// Sites that ask for a name and password (HTTP Basic, the fixture's `/protected`): Ikago's own prompt answers on the
/// engine in front, a refused try asks again saying so, Cancel shows the site's own page, and the request carries the
/// host and realm the prompt names. Chromium's own sign-in window never shows.
@MainActor
enum SignInPromptChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ label: String) {
            print("IKTEST signin \(value ? "PASS" : "FAIL") \(label)")
            if !value { failures += 1 }
        }
        defer {
            SiteSignInPrompt.answerForChecks = nil
            SiteSignInPrompt.asked = []
            print("IKTEST signinchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
        }
        func wait(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
            for _ in 0..<Int(seconds * 10) { if condition() { return true }; try? await Task.sleep(for: .milliseconds(100)) }
            return condition()
        }
        let state = browser.state
        let chromiumWindows = { NSApp.windows.filter { ChromiumWindowGuard.isChromiumWindow($0) && $0.isVisible && $0.alphaValue > 0 }.count }
        let before = chromiumWindows()

        // A wrong password first, then the right one.
        SiteSignInPrompt.asked = []
        SiteSignInPrompt.answerForChecks = { request in
            request.failures == 0 ? .init(user: "fixture-user", password: "wrong") : .init(user: "fixture-user", password: "fixture-pass")
        }
        let url = base + "/protected"
        guard let tab = state.newTab(url: url) else { return check(false, "the fixture opens") }
        check(await wait(10) { state.tab(tab.id)?.title == "Signed in" }, "the page opens after signing in")
        let asked = SiteSignInPrompt.asked
        check(asked.count == 2 && asked.last?.failures == 1, "a refused password asks again, saying it wasn't accepted")
        check(asked.first.map { $0.host == "127.0.0.1" && $0.realm == "Fixture area" && !$0.proxy && !$0.secure } == true,
              "the prompt names the host and realm, and warns the connection isn't private")
        state.closeTab(tab.id)

        // Cancel: the site's own page, and no more prompts.
        SiteSignInPrompt.asked = []
        SiteSignInPrompt.answerForChecks = { _ in nil }
        guard let cancelled = state.newTab(url: base + "/protected-other") else { return check(false, "the fixture opens again") }
        check(await wait(10) { state.tab(cancelled.id)?.title == "Sign in needed" }, "Cancel shows the site's own page (\(state.tab(cancelled.id)?.title ?? "-"))")
        check(SiteSignInPrompt.asked.count == 1 && SiteSignInPrompt.asked.first?.realm == "Other area", "Cancel asks once, for the other realm (\(SiteSignInPrompt.asked.count))")
        check(chromiumWindows() == before, "no Chromium window appears")
        state.closeTab(cancelled.id)

        check(await SiteSignInPrompt.ask(.init(host: "a.test", port: 443, realm: "", proxy: false, secure: true,
                                               failures: SiteSignInPrompt.maxFailures), on: nil) == nil,
              "after three refusals the site gets no more prompts")
    }
}
#endif
