# Security, privacy and storage

## How it's built

- **Where data lives.** `ProtectedStorage` puts everything in the team-prefixed app group container, which other
  teams' apps can't read. WebKit's per-app folders are symlinks into it. Ad hoc builds use
  `Application Support/Ikago`.
- **Encryption at rest.** History, sessions, downloads, favicons, notes and autofill go through `SealedStorage`
  (AES-GCM, key in the login Keychain). A locked Keychain stops at launch with Try Again instead of starting empty.
- **History** has its own store beside the session (`HistoryStore`): up to 100,000 pages in `history.sealed`, with
  changes appended to `history.journal` as sealed, length-prefixed records and folded in at the next launch. A
  removal rewrites the file and deletes the journal, so nothing removed stays on disk. It loads off the main thread
  and merges with what the session already holds (history from older sessions, visits made while loading); until
  then nothing is written to it and the session keeps carrying history (`historyReady`), or a save would read as
  everything deleted. Only the first window's state owns the store. The address bar ranks a cached slice
  (`OmniboxHistoryIndex`), never all of history per key. `historystorechecks` measures a full history.
- **Website data** is one store per Space (`WebProfiles`). The Default Space uses an identifier store
  (`ProtectedStorage.defaultStoreID`), never WebKit's `.default()`. Chromium keeps its own cookie store.
  `EngineCookieSync` copies sign-ins between the engines.
  Deleting an isolated Space erases its data and removes its store's folder (`WebProfiles.removeStore`). WebKit won't
  remove a store a closing page still holds, so 30 s after launch `removeOrphanStores` removes stores no Space uses
  that hold no data records. A store with any data is never swept, whatever its Space.
- **Leftovers on disk.** At launch, while no other copy of Ikago runs (`isOnlyInstance`), `ProtectedStorage` removes
  WebKit's blob files and media cache from the temporary folder, and extension rule lists WebKit never finished
  compiling (`ContentRuleList` plus six characters, beside `DeclarativeNetRequestContentRuleList.data`), tens of MB
  each, which nothing else ever removes. Debug builds are ad hoc signed and can't open the container, so checks of
  WebKit's own stores need a signed build.
- **Permissions.** Every kind is in one catalog (`PermissionKinds.swift`). Requests go through `PermissionRequest`,
  which denies itself if dropped. The window asks with its own prompt (`PermissionPrompt`); answers are stored in
  `SitePermissions`. Sharing the screen is the exception: it has its own prompt (Share Window… / Share Screen… /
  Don't Allow), is asked every time, and is never saved or listed on the site card (`PermissionRequest.Kinds.screen`
  is outside the catalog, so `applyPermission`, `noteRequested` and `rememberedDecision` ignore it; it never joins
  another request's prompt). See `engines.md`.
- **Network.** HTTPS policies, tracker and cookie rules are WebKit content rule lists, plus CEF request handlers on
  Chromium. Third-party cookies are blocked on both. Phishing lists (`SiteSafety`, `ThreatHosts`) download and match
  on this Mac; no address is sent anywhere.
- **Live folders** (`LiveFolderFetcher`) fetch the feeds and GitHub searches the person asked for, each on its own
  ephemeral session: no cookies, credentials or cache, bodies cut at 2 MB, plain HTTP only where HTTPS-only mode allows it,
  and a redirect never leaves http(s) or carries the token to another host. Feeds, feed discovery, dates and GitHub's answer
  are outside data (`LiveFeedParser`, `LiveFeedDiscovery`, `LiveFeedDate`, `GitHubSearch.parse`): bounded sizes, entries,
  depth and text, dates checked field by field, a page that is no feed is nil; each has seeds in `parserfuzzchecks`. The
  optional GitHub token (`GitHubAccess`, one for the profile) is sealed in `github.sealed` beside the session, never in the
  session, preferences or a log, and goes only to GitHub's API address (`GitHubSearch.sendsToken`); the sheet shows only that a
  token is saved, and Remove deletes the file. A token that can't be sealed is refused, never kept plain.
- **Home photo of the day** is the one feature that fetches pictures on its own, so it is off until the person turns it on
  and forgets everything when they turn it off. It contacts only Wikimedia (`commons.wikimedia.org`, `thumb.` and
  `upload.wikimedia.org`) with its own ephemeral session: no cookies, credentials or cache, a User-Agent that names Ikago
  and its public project page, never on Low Data Mode, one request at a time. Nothing about the person is sent; the
  request is the same for everyone except a random starting letter. Its cache (`HomePhoto/`, candidates and two
  photos) is public data in plain files beside the session, not in it. See `page-features.md`.
- **Engine suggestions** keep two optional preferences (`suggestsWebKit`, `siteSuggestionsOff`): a list of registrable sites,
  never an address or page. Private windows save neither; their "don't ask" (the card's ×) lasts for the window.
- **Passwords.** Two sources (`PasswordSource`): Apple Passwords on WebKit, or Ikago's own `PasswordVault`, where each
  password is sealed to a Secure Enclave key that needs Touch ID per fill. On a Mac with Touch ID the login list shows
  the system's indicator (`LAAuthenticationView`, paired with the list's own `LAContext`): a touch fills the highlighted
  row, no Return first, and that context unlocks that one password (`PasswordSuggestionsPresenter.takeUnlocked`, then
  invalidated). Closing the list invalidates it, so a touch can't fill later. `LAAuthenticationView` cancels its wait
  (LAError -4) unless it is wholly visible, and AppKit allows one per window (a second one traps). So the presenter
  owns the one indicator: it goes into the header's `TouchIDSlot` only once the list has fully appeared (the appear
  animation's `.removed` completion), a new context replaces it (old one out first), and it leaves before the list
  fades out. The wait's start and end (LAError code only) go to the `password-list` log. Without Touch ID, Return or a click asks as before. On Chromium, Chromium's own password manager and Autofill (`credentials_enable_service`,
  `autofill.profile_enabled`, which also drives Autocomplete, the list of values once typed into a field, and
  `autofill.credit_card_enabled`) are set off on every launch (`IKCEFSecurity` `Apply`), or Chromium's popup showed
  over Ikago's list; `chromiumFillsOff` in its snapshot reports it. `PasswordKeyScript` and `FormFillScript`
  run in isolated worlds and get values as call arguments. Saving and strong passwords are `PasswordSaving` and
  `PasswordGenerator`. Cards are sealed to the vault's key too.
  Logins saved here and not yet in Apple Passwords are `unexported`; `awaitingExport` is those not set aside by Ignore
  This Time (`Login.exportIgnored`, sealed in the vault file, never in defaults). The blue dots (Passwords, and its Saved
  tab through `SettingsBadges`) and the weekly reminder read `awaitingExport`. A changed password is a new login, so it
  asks again; Export New uses `unexported`, while Export All (when caught up, or in the menu) sends every login so
  Apple Passwords can catch any missed ones and skip duplicates automatically. Signed builds with Developer ID
  provisioning profiles (`scripts/package_app.py`, `.profiles/`) embed `IkagoCredentialProvider.appex`
  (`CredentialProvider/`, `com.apple.developer.authentication-services.autofill-credential-provider` plus
  `com.apple.application-identifier` and `com.apple.developer.team-identifier` on both app and extension) and hand
  logins directly to Apple Passwords via macOS 26 `ASCredentialExportManager` (`PasswordCredentialExchange`), writing
  no file to disk. Ad hoc debug builds fall back to CSV export owned by `PasswordExportHandoff`, not the Settings view:
  it stays until the person clicks Imported, Erase File (`complete`, which marks its logins exported), clicks Cancel
  (`cancel`), after ten minutes (`expire`), or at quit. Never auto-erase from file access time: Spotlight, Finder,
  QuickLook and iCloud Drive read newly written files on their own and deleted the export before Passwords could import
  it. Settings ▸ Passwords ▸ Saved (`PasswordSettingsSection`, `PasswordDetailView`) lets the person inspect, reveal
  (Touch ID per reveal, 30s auto-hide and clear on resign-active/disappear), copy (concealed/transient pasteboard with
  60s auto-clear), add, edit (`PasswordVault.update`), and delete (with confirmation) saved logins.
- **Extensions.** Web Store packages are verified by `CRXVerifier` before unpacking. `ExtensionAccess` decides
  per-site access on both engines, and `ExtensionSync` keeps Web Store extensions in step between them. Safari
  extensions are found (`SafariExtensionScanner`), never added by themselves.
  Desktop-app connections (native messaging) work on Chromium: `ChromiumNativeHosts` copies host files into
  `Chromium/NativeMessagingHosts` (Chromium's user folder for them) from the system-wide folders at launch and from a
  Chromium browser's own folder on import, the one moment Ikago may read it (macOS protects it otherwise). Each file
  is checked: a plain name, `stdio`, an existing program, only extension origins. A host may still refuse a browser
  it doesn't recognize. Not on WebKit. `CEF_NATIVE_MESSAGING_OK` in the Chromium checks.
- **Import** reads other browsers' files read-only (`Import/`, `ImportFileParser`). macOS hides their folders until the
  person allows each one, so discovery shows a "needs access" entry and opens the folder picker, after a card that says
  what comes (`ImportAccessPrompt`; Full Disk Access for Safari gets one too, before System Settings opens).
  Bookmark folder names are shortened at whole characters to fit the saved UTF-8 byte limit. Ikago's own export and
  re-import support the same folder depth as saved sessions.
  Addresses and cards (`AutofillImport`): Chromium's `Web Data` (`addresses`/`local_addresses` with their type tokens,
  or the older `autofill_profiles` tables) and Firefox's `autofill-profiles.json` (addresses only; its card numbers are
  sealed to Firefox's own key). Chromium card numbers open with the same Safe Storage key as cookies (asked for once
  per import, Web Data has no domain prefix) and go straight to `AutofillStore.saveCard`; a number that fails Luhn is
  skipped and reported, never guessed. `autofillimportchecks` (inside `importchecks`).
- **Agents.** `AgentServer` listens on loopback only, refuses requests with an `Origin`, and needs the sealed token.
  An agent's name only labels it and grants nothing. `fill` checks every field before it changes one: a password or card
  field refuses the whole call. The Claude app only starts local programs, so `ikago-mcp`
  (`AgentBridge/`, built into `Contents/Helpers/`) passes its stdio messages to the server over HTTP and turns a refused
  connection or a wrong token into a JSON-RPC error that says what to do. Connect in Settings ▸ Agents
  (`AgentConnections`) writes only the `ikago` entry into the agent's own settings (`claude_desktop_config.json`,
  `~/.claude.json`, `~/.codex/config.toml`), keeps the rest of the file and its permissions, and refuses a file it can't
  parse. Those files hold the token in plain text, in that agent's own storage, as when the person copies the setup by
  hand. Entries already there are rewritten when the token is reset or the port changes; an agent never connected is
  never written. Agents open their tabs in the Agents group (`tabs-and-sidebar.md`); closing the group stops them there, hiding it
  doesn't. `DELETE /mcp` with the session id (same token, host and origin checks; 404 for an unknown session) ends a
  session, and an agent with no live session left, or silent for five minutes, is done: its tabs are released and its
  group fades out. An agent that has finished calls the `done` tool instead (`AgentTools.instructions` tell it to, and not
  to end or restart the connection): the same release and fade, but the session stays, so its next tool call works at
  once and brings the group back. Nothing in Ikago ends a live session on its own; past 64 sessions the oldest is
  dropped, never all. `ikago-mcp` sends the DELETE only when its input closes or it gets SIGTERM; Claude Code and Codex
  talk HTTP directly and rely on `done` and the silence timer.
  Tests use a temporary home folder, never the real one, and take a free port of their own.

## Traps

- **Never fall back to plain text** when sealing fails, and never touch `HTTPCookieStorage.shared` (configuring it
  loads WebKit's shared cookie file and writes it back at quit).
- **Flush cookies before quitting** (`WebProfiles.flushCookies`). WebKit's network process otherwise dies mid-write and
  loses the newest logins.
- **Camera and microphone:** `WebTab.tearDown` ends capture before detaching, or anything holding the view keeps the
  device on.
- **Private windows write nothing to disk:** no favicons, downloads history, passwords or permissions.
- **Outside files are hostile.** Clamp or check every number before converting or using it in a range;
  `parserfuzzchecks` fuzzes each parser. A history JSON holding `1e300` once ended Ikago.
- **Imports:** read sources through read-only SQLite handles, never log or keep decryption keys, and never mark a
  partial import complete. Test with an `open` launch: a terminal with Full Disk Access sees folders a normal launch
  can't.
- **App links** (`ExternalLinkOpener`): cancel the navigation before asking, keep the whole callback URL, and never log
  it.
- **Never bypass TLS errors,** never claim live Safe Browsing, never borrow an API key.
- **Checks use disposable stores** and a fixed test key, never the real Keychain or the person's stores
  (`usesRealStores`).
