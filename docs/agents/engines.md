# Engines: WebKit and Chromium

## How it's built

- **`WebTab`** (`Engine/Shared/`) is the one protocol both engines implement. Everything outside `Engine/` talks to it.
  `TabController` starts, unloads and wakes a tab's page (`startIfNeeded`).
- **WebKit.** `Engine/WebKit/WebTab.swift` creates every `WKWebView` and is its navigation and UI delegate.
  `WebProfiles` maps a Space to its website data store.
- **Chromium.** `CEFWebTab` (`Engine/Chromium/`) wraps an `IKCEFPage` from the Objective-C++ bridge (`CEF/Bridge/`).
  Pages are embedded Alloy-style browsers. Chromium starts only at launch, and only when the default engine or a
  site rule needs it.
- **Which engine.** `BrowserRuntime.engine` is the default. `BrowserRuntime.running` is what this launch runs (WebKit
  always, Chromium when needed). Ask a page or tab its `engine`; never assume one engine per launch.
- **Engine order** for a page (`SiteEngines.engine(for:preferences:spaceEngine:isPrivate:)`): the person's site rule,
  then the tab's Space engine (`SpaceProfile.engine`, nil follows the default), then the default; an engine this launch
  doesn't run hands over to the next. Private windows always use the default. `setSpaceEngine` moves the Space's sign-ins
  (`EngineCookieSync.spaceEngineChanged`) before its tabs follow (`siteEnginesChanged`).
- **Per-site engines** (`SiteEngines`): the person's own rules and lists they chose map hosts to an engine.
  Main-frame navigations to another engine's site hand off (`EngineHandoff`), parking the old page for Back. Sign-ins
  follow: `EngineCookieSync` copies a site's cookies to its new engine.
- **Appearance.** Chromium pages follow Ikago's light/dark mode through `NSApp.appearance` (`ChromiumAppearance`).
  macOS's own mode comes from `SystemAppearance`.
- **Media.** Ikago always ships its own CEF (`scripts/build_cef.py`: unforked, pinned Chromium, patches in `CEF/patches/`).
  It builds like Chrome's release: official, PGO with Google's profiles, ThinLTO, and `framework-link-optimization.patch`
  links the framework at Chrome's `thinlto_optimize_max` (CEF's default link does no cross-module optimization: about
  10% on Speedometer). Benchmark a copy of `cefclient.app`: launching it from the build folder can hang.
  It decodes H.264, HEVC and AAC through macOS (VideoToolbox, AudioToolbox): FFmpeg keeps Chromium's branding, so no
  software H.264/AAC decoder is compiled in (the script audits this). It installs to the main checkout's `.cef/private/`
  with `cef-private.json`; `fetch_cef.py` copies it into `.cef/distribution` only when its Chromium equals
  `CEF/cef-lock.json`'s and the `ikago-codecs.json` marker is there (otherwise it warns and downloads the stock CEF for
  development, and never deletes the private build). `release.py` refuses to publish without that marker. Pages play
  their own video; Ikago rewrites no media and adds no fallback player. DRM video still belongs on WebKit, and
  `UnplayableMedia` reports it. `CEFCodecChecks` (in `run_chromium_checks.py`) plays an H.264 + AAC MP4 written at check
  time, as a file and through Media Source.
- **Site lists** (`SiteEngineList.all`): ids are saved in preferences, so never rename or reuse one; a new list is just
  unset. A host is registrable and appears in one list only (`siteenginelistchecks`). Settings ▸ Engine by Site shows
  each list open to its sites; favicons come from the cache only, because listing sites must never contact them,
  asked once per site after the glyph appears (`SiteGlyph`). Lists hold the big names only; the person's own sites
  cover the rest. A rule is found label by label up the host (`SiteEngineList.index`), never by scanning every list:
  page loads and the Settings chips both ask it.
- **"Play it in WebKit?"** (`EngineSuggestions`, `EngineSuggestionCard`). `MediaPlaybackScript` calls
  `__ikagoMediaProblem` on `encrypted` (protected media) and on an `error` of code 3 or 4 with a source; the page state
  script (Chromium only) reports `{mediaProblem}` once per kind per frame, `CEFWebTab` once per document, and
  `TabController` turns it into a per-window suggestion for the top site (frames count toward it). It never switches
  anything: Open Once moves one tab (`EngineCookieSync.siteOpensOnce` first), Always is a site rule, the card's ×
  (always shown) is saved in `siteSuggestionsOff` (private windows remember nothing; `hide` is for the window). It skips popups
  and web apps. A Chromium rule doesn't silence it: a site the person switched to Chromium by hand (the site card, a list) is where its video then fails, and the tab that follows the rule reports like any Chromium page. A WebKit rule never reaches it (the page isn't on Chromium). Limits: a direct 404 media file also errors with
  code 4; a stalled H.264 stream that never errors is not detected. `enginesuggestionchecks` runs the real flow against
  `scripts/fixtures/media-problem.html` (Chromium launch).
- **Page state on Chromium** (media, theme, passwords) reports through per-document isolated worlds and
  `Runtime.addBinding`, never polling.
- **Element fullscreen and Esc.** WebKit puts a video's fullscreen in a `WebCoreFullScreenWindow` of its own (a Space
  of its own), which takes Esc. On Chromium (`ChromiumFullscreen`) the page's view fills Ikago's window and the window
  goes full screen only if it wasn't (`tookWindowFullScreen`), so leaving gives back only what the video took.
  Alloy pages don't handle Esc: the bridge's `OnPreKeyEvent` calls `ExitFullscreen` and consumes the key while the page
  is fullscreen. An Esc left over would reach the window, whose own full screen ends on Esc (AppKit, and WebKit's page
  view too, not through `cancelOperation:`), so `BrowserWindow.sendEvent` drops Esc while a page of the window
  reports `isElementFullscreen` and asks it to leave (`WebTab.exitElementFullscreen`). `fullscreenescapechecks`
  drives it with real transitions (a Chromium launch needs `IKAGO_TEST_FULLSCREEN=1`, which lifts Chromium's
  focused-page rule for element fullscreen in test mode); `CEFPictureInPictureChecks` covers the bridge's Esc.
- **Picture in Picture.** On WebKit it's macOS's own, turned on by SPI. On Chromium, `ChromiumPictureInPicture` moves
  the page into Ikago's floating panel.
- **DevTools** dock inside the window (`DevToolsDock`): Chromium's DevTools window, frameless, a child of Ikago's
  window over room the page gives it. The page view keeps filling its pane; the dock asks it for room along one edge
  (`IKCEFPage.contentInsets`, Chromium's view fills `contentFrame`), from the page's `geometryHandler`, which runs in
  the page's own layout before Chromium's view is placed. The divider and bar are the page view's subviews. So the page
  and DevTools move in the same layout pass, live resizes and dragging the divider included; an earlier version moved
  the page view and caught up on `NSWindow.didUpdateNotification`, which doesn't come during a live resize, and both
  sprang back to their old sizes until the mouse went up. Code that maps page points to CSS pixels uses
  `contentFrame`, never the view's bounds. Fullscreen and picture in picture give the page all its room (`isAway`).
  The size is saved when a drag ends; test runs never read or save it. `devtoolsdockchecks` (a Chromium page in front).
- **Removing Chromium** (`ChromiumRemoval`) deletes its data folders, and leaves the framework in the bundle (deleting
  it breaks the signature).
- **Updates.** CEF is pinned in `CEF/cef-lock.json`; `scripts/check_cef_update.py` and `chromium_lock.py` move it.

## Traps

- **Page lifetime.** `CreateBrowser` keeps an unretained pointer to its parent view and builds the browser later.
  `IKCEFUnsettledPages` holds each page until it attaches or closes, and popups get the same hold
  (`holdUntilSettled`). Dropping either brings back a use-after-free crash.
- **Quitting** waits until every Chromium browser has closed (`IKCEFRuntime.canShutdown`). A page no window's content
  owns (the link preview's) must close in `closeAllPages()`, or ⌘Q hangs.
- **Never take a Chromium page out of the window, and never resize it frame by frame.** Its layers drift and it draws
  shifted or blank. Move views straight between parents, size once, never `removeArrangedSubview`.
  The sidebar's, the page assistant's and the address bar's animations keep to this through `ContentHost` (`tabs-and-sidebar.md`).
- **Privacy keys.** Chromium calls protected macOS services on its own (Bluetooth on Google sign-in, local network,
  speech). A missing `NS…UsageDescription` makes macOS kill the app. Keep `Info.plist`'s keys a superset of Chrome's;
  `check_crash_risks.py` (run by packaging) checks them.
- **Chrome features that need Chrome's tab UI crash.** CEF pages have no Chrome tab, so a feature that opens Chrome's
  own bubble, chooser or dialog can dereference a missing tab, wait forever, or put a window on screen. FedCM (Google's
  sign-in prompt) crashed once a provider returned accounts, digital ID requests opened a window, and Bluetooth, USB,
  serial and HID requests never answered (no device chooser): all are off (`IKCEFRuntime`, checked by
  `CEF_FEDCM_OFF_OK`). Serial has no browser feature switch, only the page feature (`disable-blink-features`). `scripts/web_feature_sweep.py` asks
  for every such feature from a page; run it after a Chromium update. A crash that needs saved state (a signed-in
  account) needs a fixture of its own: test profiles have none.
- **Sites that ask for a password** (HTTP Basic, Digest, NTLM, proxies) get Ikago's own sheet on both engines
  (`SiteSignInPrompt`): WebKit through `webView(_:respondTo:)`, Chromium through `GetAuthCredentials`, which CEF only
  calls with `disable-chrome-login-prompt` (`IKCEFRuntime`); without it Chrome's dialog opens as a window of its own.
  The bridge always answers (true), counts refused tries per host and realm, and cancels when the page is gone. The
  engines remember a sign-in for the session. Cancel shows the site's own 401 page (`.rejectProtectionSpace` on
  WebKit). `signinchecks:<base>`.
- **Sharing the screen** (`getDisplayMedia`) asks through the same prompt on both engines but never saves the answer:
  `PermissionRequest.screenShare` (kind `.screen`, not in the catalog) is answered with `ScreenShareSource` (window or
  screen) or nil, and only the top frame's own site may ask. The answer chooses the kind of macOS sharing picker and
  the page gets only what is picked there. WebKit: the private `_webView:requestDisplayCapturePermissionFor…` delegate
  method answers Deny 0, ScreenPrompt 1, WindowPrompt 2 (`ScreenShareSource.webKitDecision`) and WebKit opens its
  ScreenCaptureKit picker; `WKPreferences._screenCaptureEnabled` is already on, and there is no picker preference to
  set. Chromium: `IKCEFMediaRequest.resolveScreen:` allows `DESKTOP_VIDEO` (with `DESKTOP_AUDIO` only when the site
  asked) and adds Ikago's private bit `1 << 30` for a window; the private CEF build opens `SCContentSharingPicker`
  for that (`CEF/patches/screen-share-picker.patch`, with `UseSCContentSharingPicker` enabled in `IKCEFRuntime`).
  **Screen sharing on Chromium needs that private CEF build:** stock CEF, given `DESKTOP_VIDEO`, shares the whole
  desktop with no picker. A mix of devices and desktop capture is denied, and a plain `resolve:YES` on a screen
  request denies. `screensharechecks:<base>` answers at the mapping layer (it never opens macOS's picker; the real
  page is only ever given Don't Allow); `CEFCaptureChecks` covers the Chromium request.
- **Printing.** ⌘P (File ▸ Print, the page menu, the command bar) opens Ikago's own Print card (`PrintPageSheet`, a
  sibling of Save Page), on both engines. `WebTab.exportPDF(PrintLayout)` makes the paginated PDF: Chromium prints it
  (`IKCEFPage.savePDF`: paper, landscape, 0.5 inch margins, scale, backgrounds; its own headers are off), WebKit cuts
  `createPDF` slices of the page and sets them on paper pages (`PrintPDF.compose`; a print operation hangs without its
  sheet). WebKit lays the page out at the window's width and only fits that width to the paper, so it has no Scale
  and no Backgrounds choice (`BrowserEngine.scalesPrints`, `printsBackgroundChoice`; the card hides them). Headers,
  footers and the page range are done afterwards, the same for both engines, on the PDF's bytes off the main thread
  (`PrintPDF.finish`). `PrintJob` runs both steps and drops a stale result. Print sends those pages to a PDFKit
  `NSPrintOperation` configured from the card (`PagePrinter`: printer, copies, paper, no panel); Show System Dialog
  runs the same operation with macOS's panel as a sheet. Nothing prints while the window has a sheet, so none stacks. A
  page's own `window.print()` still gets macOS's print panel from Chromium (`PrintingContextMac` runs it modally; it
  can't be a sheet), the system's panel and not a Chromium window; it is meant to reach the card through a CEF patch
  later. `printchecks:<base>` (both engines), `PrintPageRange` is in `parserfuzzchecks`.
- **Chromium's own dialogs** that remain are top-level windows placed over Ikago's. `ChromiumWindowGuard` attaches
  them to that window, and the page on screen closes them before it goes (`closeDialogs(on:)`): left open, Chromium
  closed one after its page was freed and crashed.
- **WebKit popups** must return a web view built from the configuration WebKit passes in, synchronously, or
  `window.opener` (OAuth) breaks.
- **Decision handlers run exactly once,** or WebKit raises. Permission handlers go through `PermissionRequest`.
- **Extensions load before tabs exist.** `webExtensionController` is read when a web view is created.
- **KVO on `WKWebView`** fires on the main thread; observers use `MainActor.assumeIsolated`.
- **No document-start scripts on Chromium** unless needed: registering one stalls Back through a
  restored tab's history.
- **Never enable DevTools' `Runtime` domain** on pages: pages can detect it.
- **Audio.** Both engines play their own audio. Never route WebKit media through Web Audio (cross-origin media goes
  silent), and don't install a `CefAudioHandler`.
- **`buttonNumber`** in `WKNavigationAction` is a mask (middle = 4), unlike AppKit (middle = 2).
- Runtime checks use disposable profiles, a mock keychain and fake devices. They never show a Chromium window
  (`CEFHiddenServiceChecks`).
