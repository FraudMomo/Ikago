#if DEBUG
import AppKit
import WebKit
import IKCEFBridge

/// Sharing the screen (`getDisplayMedia`): the prompt's three answers, what each hands each engine, and that nothing is
/// remembered. Never opens macOS's picker: answers stop at the mapping, and the real page only ever gets Don't Allow.
@MainActor
enum ScreenShareChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        guard WebProfiles.isTestMode, URL(string: base)?.host == "127.0.0.1" else { return }
        let state = browser.state, original = state.browserPreferences.sitePermissions
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST screenshare \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        defer {
            state.browserPreferences.sitePermissions = original
            print("IKTEST screensharechecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
        }

        // What each answer hands each engine.
        check(ScreenShareSource.webKitDecision(nil) == 0 && ScreenShareSource.webKitDecision(.screen) == 1
              && ScreenShareSource.webKitDecision(.window) == 2, "WebKit gets Deny 0, ScreenPrompt 1, WindowPrompt 2")
        let video: UInt32 = 1 << 3, audio: UInt32 = 1 << 2, windowBit: UInt32 = 1 << 30
        check(IKCEFMediaRequest.screenPermissions(for: .screen, audio: false) == video
              && IKCEFMediaRequest.screenPermissions(for: .window, audio: false) == video | windowBit
              && IKCEFMediaRequest.screenPermissions(for: .screen, audio: true) == video | audio
              && IKCEFMediaRequest.screenPermissions(for: .window, audio: true) == video | audio | windowBit
              && IKCEFMediaRequest.screenPermissions(for: .none, audio: true) == 0,
              "Chromium gets desktop video, the window bit for a window, audio only when asked, nothing for a denial")
        check(ScreenShareSource.chromium(nil) == IKCEFScreenSource.none && ScreenShareSource.chromium(.screen) == IKCEFScreenSource.screen
              && ScreenShareSource.chromium(.window) == IKCEFScreenSource.window, "Ikago's answers map onto the bridge's")
        check([ScreenShareText.window, ScreenShareText.screen, ScreenShareText.decline] == ["Share Window…", "Share Screen…", "Don’t Allow"]
              && ScreenShareText.title(host: "meet.example") == "Share your screen with meet.example?", "the prompt's words")

        browser.open(base + "/?screenshare", inNewTab: true)
        for _ in 0..<250 {
            if state.activeTab?.isLoading == false && state.activeTab?.url.hasSuffix("screenshare") == true && browser.activeController?.page != nil { break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard let controller = browser.activeController, let page = controller.page as? WebKitTab, let tabID = state.activeTabID else {
            return check(false, "fixture loaded")
        }
        try? await Task.sleep(for: .milliseconds(300))
        let origin = "http://127.0.0.1", host = "127.0.0.1"
        var answers: [ScreenShareSource?] = []
        func ask(main: Bool = true) { page.requestScreenShare(origin: origin, isMainFrame: main) { answers.append($0) } }

        // The prompt, and its three answers.
        ask()
        check(browser.chrome.permissionPrompt?.kinds == .screen && answers.isEmpty, "a screen request shows the screen-sharing prompt")
        browser.finishPermission(.share(.window))
        check(answers.count == 1 && answers[0] == .window && browser.chrome.permissionPrompt == nil, "Share Window… offers the window picker")
        ask()
        browser.finishPermission(.share(.screen))
        check(answers.count == 2 && answers[1] == .screen, "Share Screen… offers the screen picker")
        ask()
        browser.finishPermission(.dismiss)
        check(answers.count == 3 && answers[2] == nil, "Don't Allow denies")
        ask()
        browser.finishPermission(.allow(.always))
        check(answers.count == 4 && answers[3] == nil, "a plain allow does not share anything")

        // Never remembered: asked again every time, and nothing saved or listed for the site.
        ask()
        check(browser.chrome.permissionPrompt?.kinds == .screen, "it asks again every time")
        browser.finishPermission(.dismiss)
        check(state.browserPreferences.sitePermissions == original && state.listedPermissions(host: host, tabID: tabID).isEmpty,
              "nothing is saved or listed as a site permission")
        check(!PermissionRequest.Kinds.each.contains(.screen), "it is not in the permission catalog")

        // Only the top frame may ask.
        let before = answers.count
        ask(main: false)
        check(answers.count == before + 1 && answers.last! == nil && browser.chrome.permissionPrompt == nil, "a subframe's request is denied without a prompt")

        // It stays apart from other requests: a camera request neither joins its prompt nor is answered by it.
        var cameraAnswers: [WKPermissionDecision] = []
        ask()
        browser.tabController(controller, requestsPermission: PermissionRequest(origin: origin, kinds: .camera) { cameraAnswers.append($0) })
        check(browser.chrome.permissionPrompt?.kinds == .screen, "a camera request does not join the screen prompt")
        browser.finishPermission(.share(.screen))
        check(cameraAnswers.isEmpty && browser.chrome.permissionPrompt?.kinds == .camera, "it gets its own prompt after")
        browser.finishPermission(.dismiss)
        check(cameraAnswers == [.deny], "and that is answered on its own")

        // Dropped or closed: denied.
        let kept = answers.count
        ask()
        controller.host?.tabControllerDidClose(controller)
        check(answers.count == kept + 1 && answers.last! == nil && browser.chrome.permissionPrompt == nil, "a closed tab denies its request")
        func dropped() { _ = PermissionRequest.screenShare(origin: origin) { answers.append($0) } }
        dropped()
        try? await Task.sleep(for: .milliseconds(200))
        check(answers.count == kept + 2 && answers.last! == nil, "a request that is dropped denies")

        // WebKit finds the private delegate method by its selector: without it, it denies every request.
        check(page.responds(to: NSSelectorFromString("_webView:requestDisplayCapturePermissionForOrigin:initiatedByFrame:withSystemAudio:decisionHandler:")),
              "WebKit's display-capture delegate method is exported")

        // The real page path: only where the page's document has focus (getDisplayMedia refuses a page in the background,
        // as in a test run with the window behind), the page's request reaches the same prompt, and Don't Allow rejects it.
        let focused = (try? await page.webView.evaluateJavaScript("document.hasFocus()")) as? Bool == true
        if focused {
            // In the page's own world: the API's evaluation counts as a click there, which getDisplayMedia requires.
            _ = try? await page.webView.evaluateJavaScript("""
                window.__share = 'pending'
                navigator.mediaDevices.getDisplayMedia({video: true}).then(() => { window.__share = 'allowed' }, e => { window.__share = e.name })
                true
                """)
            for _ in 0..<150 where browser.chrome.permissionPrompt == nil { try? await Task.sleep(for: .milliseconds(20)) }
            check(browser.chrome.permissionPrompt?.kinds == .screen, "the page's getDisplayMedia shows the prompt")
            browser.finishPermission(.dismiss)
            var result = "pending"
            for _ in 0..<150 where result == "pending" {
                try? await Task.sleep(for: .milliseconds(20))
                result = (try? await page.webView.evaluateJavaScript("window.__share")) as? String ?? "pending"
            }
            check(result == "NotAllowedError", "Don't Allow rejects the page's request (got \(result))")
        } else {
            print("IKTEST screenshare SKIP the page's own getDisplayMedia: its document has no focus in this run")
        }
        state.closeTab(tabID)
    }
}
#endif
