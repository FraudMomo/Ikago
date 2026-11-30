# Roadmap

Ikago is a native macOS browser built around a calm, keyboard-friendly workspace: vertical
or top tabs, Spaces, split view and a command bar, with web extensions and a choice of
engine. This roadmap describes where the project is and where it is going. It is a
statement of direction, not a schedule.

**Status:** ✅ Complete · 🚧 In progress · 🗓 Planned

---

## Phase 1: Native browser foundation ✅

A complete everyday browser on Apple's WebKit, written in Swift 6 with AppKit and SwiftUI.

- The sidebar, with an optional row of tabs and an address bar above the page (Top Tabs)
- Spaces, each with its own tabs, pinned tabs, groups, colors and optionally its own website data
- Split view with up to four panes as columns, rows or a grid, built by dragging tabs onto the page
- Tab groups, pinned essentials, a bookmarks bar, and nested bookmark folders
- Address field with ranked suggestions from history, bookmarks, open tabs and search
- Built-in History, Downloads, Bookmarks and searchable Settings pages
- A first-launch welcome: engine, layout, importing from another browser, extensions and search, which can be shown again from Settings
- Atomic session save and restore with a backup, plus optional tab hibernation
- Full screen with a hiding sidebar and top bar, and a media player in the sidebar
- Liquid Glass design that respects Reduce Motion and Reduce Transparency

## Phase 2: Extensions ✅

Run web extensions through WebKit's native `WKWebExtension` runtime.

- Install from the Chrome Web Store, from a local package, or from a Safari extension on this Mac
- Web Store packages are signature-verified (CRX3) before they are unpacked
- A permission review before install, and again when an update asks for more access
- Daily update checks that keep the working copy if an update fails
- Compatibility checks that explain what an extension can't do here
- A site-and-extensions popover in the address field

## Phase 3: Chromium engine ✅

Chromium is an optional second engine, embedded through a prebuilt CEF framework. Ikago
still draws every part of the interface.

- Choose the engine per launch, or per site with your own rules
- Sign-ins carry over when you switch engines or move a site to the other engine
- DevTools docked beside the page; no Chromium windows ever appear
- Web Store extensions sync between engines
- Out-of-process update pipeline: download, verify, build, run the check suite, then install
- Media playback translation for codecs the open-source Chromium build cannot decode

## Phase 4: Security and privacy ✅

- Permissions fail closed: camera, microphone and downloads are denied unless you allow them
- HTTPS by default, with per-site exceptions you choose
- Tracker blocking, blocked third-party cookies and partitioned third-party storage on both engines
- Phishing warnings from look-alike detection and public lists, matched locally on this Mac
- History, sessions, download history and favicons encrypted at rest, with the key in the Keychain
- All browsing data in a team-protected app group container
- A password vault that encrypts each login to a Secure Enclave key, with Touch ID for every fill
- Private windows that leave nothing on disk

## Phase 5: Import ✅

- Finds installed browser profiles automatically and imports with one click: Chrome, Edge, Brave, Arc, Dia,
  Vivaldi, Opera, Comet, Chromium, Firefox, Zen, LibreWolf, Waterfox, Floorp and Safari, each shown with its own icon
- Bookmarks, history, open tabs, tab groups and website logins where the source format allows
- Exported files: bookmark HTML/JSON/plist, session files, and cookie exports
- Password import from a CSV export, after which the export file is overwritten and deleted
- Reports unsupported or encrypted data instead of claiming a complete import

---

## Phase 6: Passwords and continuity ✅

- Saved logins listed under the sign-in field as you click or tab into it, on both engines, with Touch ID for every fill
- Offers to save new logins and update changed ones after you sign in, never for a password the site rejected
- Sign-in frames on the same site, such as Apple's sign-in inside App Store Connect
- Export to Apple Passwords with only the logins it doesn't have yet, so nothing is added twice
- Tabs and Tab Groups from Safari on your iPhone, iPad and other Macs, and Handoff of the current page both ways

## Phase 7: Everyday browsing ✅

Features people expect from a daily browser.

- ✅ Website notifications, with a permission per site
- ✅ Reader mode that strips a page to its article
- ✅ Whole-page translation on the device with Apple's Translation framework
- ✅ Address and payment card autofill
- ✅ Web apps: open a site in its own window, with a launcher for the Dock
- ✅ Save a page as a web archive or PDF

## Phase 8: Extension compatibility 🚧

Broader support for unmodified extensions through shared browser capabilities, never
per-extension patches.

- ✅ Website access for each extension on both engines: every website, or ask on each with Always Allow, Allow for
  One Day or Don't Allow, from a first-visit card, the site card and Settings
- ✅ Safari web extensions found in installed apps as soon as they arrive, each with a switch
- A published capability matrix: implemented, partial and unavailable APIs
- Runtime update events, offscreen documents and consistent extension resource origins
- Native messaging between extensions and their companion Mac apps
- On Chromium: popups that see the current tab, tab and window creation, toolbar icons and
  badges, context menus, side panels and commands
- A permission sheet for Web Store installs on Chromium

## Phase 9: Agent access ✅

Let AI agents browse with Ikago through a built-in Model Context Protocol server, safely and
visibly.

- Off by default, local connections only, and protected by a token
- Tools for tabs, navigation, reading page text and structure, clicking, typing, scrolling and screenshots
- Script evaluation behind a separate permission
- Agents work in tabs of their own, in an Agent group, and ask before acting on each new site
- Driven tabs are always marked, with Pause and Stop and an activity log in Settings

## Phase 10: Distribution 🚧

- ✅ Developer ID signing, notarization and a DMG from one release command
- ✅ App and Chromium updates through a signed update feed (Sparkle)
- ✅ Bundled Chromium credits and third-party notices
- ✅ The first public release
- ✅ A privacy policy
- ✅ Crash reports you choose to save and send yourself; nothing is sent automatically
- ✅ Private vulnerability reporting
- App Sandbox review and an independent security review
- Accessibility, keyboard and visual regression passes across both layouts

## Phase 11: Passkeys and Apple Passwords 🚧

- Passkeys saved in Apple Passwords on both engines, once Apple grants Ikago its browser passkey entitlement
- The iCloud Passwords extension, which needs the same entitlement
- Chromium's own Touch ID passkeys
- Importing passwords through Apple's Credential Exchange

## Later

- Syncing Spaces, bookmarks and settings between your own Macs through iCloud
- Spell checking on Chromium pages

---

## Limitations and known issues

- **Devices from websites.** Sites can't connect to Bluetooth, USB, serial or HID devices themselves (Web
  Bluetooth, WebUSB, Web Serial, WebHID), on either engine. Safari doesn't offer them, and Firefox offers only
  Serial. On Chromium they need Chrome's device chooser, which Ikago's pages don't have, so a request waited
  forever; they are now off, and sites show their own "use another browser" note. Devices connected through macOS
  (headphones, keyboards, drives, printers, cameras) are not affected.
- **Browser sign-in prompts on Chromium.** The automatic "Sign in with Google" prompt (FedCM) and digital ID
  requests are off: both need Chrome's own windows, and FedCM crashed Ikago. Sites fall back to their ordinary
  sign-in buttons, as in Safari and Firefox.
- **Sites that ask for a username and password** (HTTP authentication). On Chromium, its own Sign in box opens on
  the window; while it is open the page behind it reads "Can't open this page". WebKit pages can't sign in to these
  sites yet.
- **Printing on Chromium** opens the macOS print panel on its own instead of on the window, as WebKit pages do.
- **Sound indicator on Chromium.** The tab's speaker comes from an isolated script that watches `<audio>` and
  `<video>` players, including those in open shadow roots. It can't see players embedded from another site (a
  YouTube or Spotify embed runs in its own process under site isolation), Web Audio (games, synths, some music
  apps) or `Audio` objects never added to the page. CEF exposes no per-tab audible signal, and its audio handler
  would take over playback. Embedded players could be reached later by attaching to child frames over DevTools
  (`Target.setAutoAttach`); Web Audio needs an audible signal from CEF. WebKit tabs are fully covered through
  WebKit's own flag.
