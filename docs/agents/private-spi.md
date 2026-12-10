# Private SPI in use

Each use is guarded (`responds(to:)`, `dlsym` or a check before calling), so a WebKit or macOS change turns the
feature off instead of crashing. Mark new uses `// SPI:` and add them here.

| SPI | Where | Why |
|---|---|---|
| `WKPreferences` `developerExtrasEnabled` | `WebTab` | Inspect Element in the page menu |
| `WKWebView._inspector` (`show`, `close`, `isVisible`) | `WebTab` | the docked Web Inspector (⌥⌘I) |
| `WKHTTPCookieStore._flushCookiesToDiskWithCompletionHandler:` | `WebProfiles.flushCookies` | write cookies before quit; no public flush |
| `WKUIDelegatePrivate` `_webView:saveDataToFile:…` | `WebTab+Delegates` | the PDF viewer's download button |
| `WKUIDelegatePrivate` `_webView:requestDisplayCapturePermissionForOrigin:initiatedByFrame:withSystemAudio:decisionHandler:` | `WebTab+Delegates` | sharing the screen (`getDisplayMedia`): the answer (Deny 0, ScreenPrompt 1, WindowPrompt 2) opens macOS's picker; without the method WebKit denies every request |
| Edit ▸ AutoFill ▸ Passwords… (`_handleInsertFromPasswordsCommand:`) | `PasswordAutoFill.swift` | Apple Passwords' panel |
| `responsibility_get_pid_responsible_for_pid` | `PerformanceSampler` | find WebKit processes that belong to Ikago |
| `WKWebView._isPlayingAudio` | `PlayingAudioObserver` | the tab's speaker for every kind of audio |
| `WKWebView._mediaMutedState`, `_setPageMuted:` (audio bit only) | `WebTab.setPageAudioMuted` | Mute Tab without touching the page's media, which players watch |
| `WKWebView._getMainResourceDataWithCompletionHandler:` | `WebTab+PageTools.pageSource` | View Source shows the page as received; the public web archive is the page as it is now |
| `WKWebView._webProcessIdentifier` | `PagePerformance` | map a tab to its process |
| `_updateMediaPlaybackControlsManager`, `_canTogglePictureInPicture`, `_togglePictureInPicture` | `MediaPictureInPicture` | Picture in Picture for Media Source video |
| `WKPreferences` `_setAllowsPictureInPictureMediaPlayback:` | `MediaPictureInPicture.allow` | WebKit turns PiP off for embedding apps |
| `NSWindow._regionForOpaqueViewsBlockingDraggableFrame:` (read only) | `TitlebarDragRegion` | The checks find where macOS drags the window under the titlebar |
| `NSWindow._hasActiveAppearance`, `_hasActiveAppearanceIgnoringKeyFocus` (overridden) | `RailOverlay` | Magnify's never-key overlay looks active with its browser window; inactive Liquid Glass is flat grey with a dark rim |
