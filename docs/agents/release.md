# Releases, updates, test builds and crash reports

## How it's built

- **Feature releases** are made from the Mac by `scripts/release.py`:
  1. Bump `scripts/release.json`. The build number only goes up; Sparkle compares it, not the version.
  2. Build with Developer ID and the hardened runtime (`package_app.py`).
  3. Notarize and staple the app and the DMG.
  4. Sign the DMG and the appcast for Sparkle.
  5. With `--publish`: move `BUILDS.md` ▸ Unreleased under the version, commit, tag `vX.Y.Z`, push, and create the
     GitHub release.

  `--check` lists what the Mac is missing. Features bump the minor version, Chromium releases the patch.
- **Chromium security releases** are automatic and run on the maintainer's Mac (`scripts/release_chromium.py`), not on
  CI: a release needs Ikago's own CEF (`build_cef.py`, H.264/HEVC/AAC decoded by macOS), which GitHub runners don't have.
  1. It looks at the CEF index; if the last release's Chromium isn't behind, it stops (no network is not a failure).
  2. It starts from that release's tag in `out/chromium-release`, never `main`, and copies the tooling from `main`
     (release, packaging, `build_cef.py`, `fetch_cef.py`, `CEF/patches`).
  3. It checks the Mac's signing, notarization and GitHub credentials, pins the new CEF, then builds the private CEF
     for it (a security update only recompiles what changed) and installs it. It refuses to go on if
     `.cef/distribution` has no `ikago-codecs.json`.
  4. It builds the checks, runs the Chromium checks (one retry) and publishes the next patch with `release.py`.
  5. `main` gets the same Chromium, version and BUILDS.md entry in a commit pushed from its own work tree, so your
     checkout is never touched. Pull before new work.
  - **Schedule:** `--install-schedule` writes `~/Library/LaunchAgents/app.ikago.chromium-release.plist` (daily, 21:00, asking before it releases,
    not committed) and loads it with `launchctl bootstrap`; `--remove-schedule` undoes it. A run missed while the Mac
    sleeps starts at wake; one missed while it is off or logged out waits for the next day. The Mac must be logged
    in, so the login keychain is available.
  - **Logs:** `out/chromium-release-logs/<time>.log` for every run (the last 30), and `launchd.log` beside them. A lock
    file (`out/chromium-release.lock`) keeps two runs from overlapping. `--trial` runs everything but publishing.
  - **Failure:** a macOS notification, and one open GitHub issue (not one per day) until it is closed. Nothing is
    published before the last step, so installed copies keep the previous release and the next run tries again.
  - Don't run `build_cef.py` by hand while a release run is going: both use `out/cef-build`.
- **Updates in the app.** `AppUpdates` runs Sparkle only when Info.plist has a feed and key, never in test mode.
  - The feed is signed, and release notes travel inside it.
  - Ikago draws its own update UI (`AppUpdateDriver`, `UpdateCard`, `SidebarUpdatePill`). Security updates can't be skipped.
  - Update only downloads and unpacks: `showReadyToInstallAndRelaunch`'s reply waits for Restart, and unanswered (or
    dismissed with Later) Sparkle installs the update when Ikago quits, so nobody loses open work to an update.
  - The update shows in one window: the frontmost, or the last frontmost while Ikago is in the background
    (`UpdatePrompt.presents(in:appearsActive:)`, `host`), so it doesn't vanish when the person switches apps.
  - Sparkle is pinned in `CEF/sparkle-lock.json`.
- **Secrets** are kept in two places:
  - On the Mac, in the login keychain: the Developer ID certificate, the `ikago-notary` profile and the EdDSA update
    key. Back the key up with `release.py --export-update-key`.
  - Nothing is kept on GitHub: the release runs on the Mac, and the GitHub CLI's own login publishes the tag and
    release. Never replace the update key: installed copies trust only the one they shipped with.
- **Test builds.** `scripts/install_test.sh` installs `/Applications/Ikago Test.app`, signed like the real Ikago but
  with its own app ID (`app.ikago.browser.test`), data folder, protected container and Keychain key (`AppIdentity`):
  it starts empty, never reads or changes the person's Ikago, and both can be open at once. It never updates itself.
  Chromium names its Keychain key "Chromium Safe Storage" in every app, so Ikago Test's Chromium uses the mock keychain
  (its data stays in its own protected container); with the real one it read Ikago's key and macOS asked for the
  password on every launch.
- **Crash reports** (`App/CrashReports.swift`) never send anything.
  - `Running.json` stays in the data folder while Ikago runs, and an `atexit` handler removes it.
  - If it's still there at the next launch, a card asks whether to report it (`CrashReportCard`).
    Only on yes does Ikago zip a summary, its `.ips` files and JetsamEvents (scrubbed of names) into Downloads and
    show it in Finder; the person sends it on. Not Now marks those reports handled.
  - Help ▸ Save Crash Report does the same for the last 7 days.
  - Symbolicate Ikago's frames with the matching binary in `out/symbols/`.
- **Credits.** Packaging copies every required license into `Acknowledgements`; a missing one stops the build.

## Traps

- **A release must be marked Latest, never a pre-release.** The feed URL is `releases/latest/download/appcast.xml`.
- **A feature release refuses to publish while a newer stable Chromium is out,** so people never go back to an older
  Chromium. Update CEF first.
- **A release refuses to publish without the private CEF** (`.cef/distribution/ikago-codecs.json`, in `release.py`
  and again in `release_chromium.py`), so no release ships without the platform codecs. Run `build_cef.py`, then
  `fetch_cef.py`.
- **Sparkle's installer may not write into the app group container.** `AppUpdates.prepareSparkleFolder()` links its
  folder outside. Copies before build 23 can't self-update, so the feed marks itself information-only for them
  (`firstSelfUpdatingBuild`).
- **Every change to updates needs a real update** from a published release; checks can't reproduce what macOS allows
  the installer.
- **A bad release is fixed by a higher version.** Never delete or move a tag.
- **Never commit or paste a certificate, key or password.**
- **macOS may write no `.ips` at all** (it throttles apps that crash often, and can kill ReportCrash when memory is
  short), so the crash summary must stand alone.
- **Packaging keeps only English CEF locale packs,** plus `en.lproj` as the fallback, ICU and the shared `.pak` files.
