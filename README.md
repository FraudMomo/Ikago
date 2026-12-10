<p align="center"><img src="Ikago/Resources/AppIconSource.png" width="88" height="88" alt=""></p>

<h1 align="center">Ikago</h1>

> I’m vibe coding the browser I want to use. AI slop? You decide.

<p align="center">A native Mac browser with Spaces, split view, and your choice of WebKit or Chromium.</p>

<p align="center">
  <a href="https://github.com/FraudMomo/Ikago/releases/latest"><strong>Download for Mac</strong></a>
  · <a href="#features">Features</a> · <a href="ROADMAP.md">Roadmap</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/media/layouts-dark.jpg">
    <img src="docs/media/layouts-light.jpg" width="900" alt="Two Ikago layouts side by side, with vertical tabs on the left and tabs above the page on the right.">
  </picture>
</p>
<p align="center"><strong>Sidebar</strong> on the left · <strong>Top Tabs</strong> on the right</p>

## Features

### Split View

Drag a tab into the page area to open up to four pages in columns, rows, or a grid.

<p align="center">
  <img src="docs/media/split.jpg" width="900" alt="Two pages side by side in split view, with the icon sidebar on the left.">
</p>

### Icon sidebar and command bar

The icon sidebar can reveal tab names on hover. Press ⇧⌘K to find browser actions, including sidebar and layout controls.

<p align="center">
  <img src="docs/media/navigation.jpg" width="900" alt="A tab name revealed in the icon sidebar beside command bar results for split view.">
</p>

### Two engines and separate Spaces

Choose WebKit or Chromium as your default and switch per site. Keep projects in Spaces with their own tabs, colors, and optional separate website data.

## Privacy

- **A cookie jar for each Space.** Cookies, sign-ins, and website storage stay separate
  in both engines. Use different accounts on the same site in different Spaces.
- **Encrypted browser data.** Ikago encrypts saved sessions, history, and autofill data
  on disk, with the encryption key stored in the macOS Keychain.
- **Local, opt-in agent access.** Agent control is off by default. When enabled, it runs
  only on this Mac, requires a token, and shows when an agent is driving a tab.

## Download

Get the latest signed DMG from [GitHub Releases](https://github.com/FraudMomo/Ikago/releases/latest). Ikago runs on **macOS 26+** on **Apple Silicon** and updates itself.

## Build from source

Ikago is written in Swift 6 with AppKit and SwiftUI. Building requires macOS 26+, Apple Silicon, Xcode 26+, CMake, and Ninja.

```sh
brew install cmake ninja
python3 scripts/build.py
open build/Ikago.app
```

The first build downloads and verifies the pinned CEF SDK. Released builds use Ikago's own CEF, built from unforked Chromium by `scripts/build_cef.py` with a few small patches (`CEF/patches/`) so Chromium tabs play H.264, HEVC and AAC through the Mac's own decoders. Building it takes a few hours and about 100 GB, and isn't needed to work on Ikago. Run `scripts/install.sh` to build and install into `/Applications`.

[Contributing](CONTRIBUTING.md) · [Architecture](AGENTS.md) · [Security](SECURITY.md) · [Privacy](PRIVACY.md)

## License

[MIT](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
