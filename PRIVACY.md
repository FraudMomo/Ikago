# Privacy

Ikago is a web browser that runs on your Mac. It has no accounts, no servers of its own, and no analytics or
tracking. Nothing you browse, type or save is sent to the people who make Ikago.

## What stays on your Mac

- **Your browsing data.** History, saved sessions, downloads, favicons, notes and autofill data are encrypted on disk,
  with the key kept in the macOS Keychain.
- **Passwords.** Apple Passwords fill through macOS's own AutoFill panel, and Ikago never sees them. Passwords saved
  in Ikago are encrypted and each fill needs Touch ID.
- **Separate Spaces.** Each Space can keep its own cookies, sign-ins and website storage.
- **Private windows** write no history, downloads, passwords or permissions to disk.
- **Translation** uses Apple's on-device translation.
- **Page assistance** uses Apple Intelligence on this Mac, and reads a page only when you ask.
- **Crash reports** are never sent. If Ikago crashes, it can save a report to your Downloads folder for you to share
  if you choose.
- **Tabs from other devices** are read from Safari's own copy on this Mac.

## What connects to the internet

Besides the websites you visit, Ikago connects only to:

- **GitHub,** to check for and download Ikago updates.
- **Phishing lists** from phishunt.io and the phishdestroy list on GitHub. They download to your Mac and are checked
  there; the addresses you visit are never sent.
- **Your search engine,** when you search. Suggestions while you type are off until you turn them on, and are
  requested without cookies.
- **The Chrome Web Store,** to install extensions you choose and check them for updates once a day.
- **Artwork for media** a page is playing, fetched from the address the page gives, without cookies.
- **Wikimedia Commons,** only if you turn on Photo of the day for Ikago Home (off by default). Ikago asks for a list of
  featured landscape photos about once a month and downloads one photo a day, without cookies and without anything
  about you.

Websites you visit see what any website sees in a browser. Ikago blocks third-party cookies and known trackers in both
engines.

## Permissions

Websites can't use your camera, microphone, location, notifications or other devices unless you allow it for that
site. You can change these at any time in Settings.

## AI agents

Agent control is off by default. When you turn it on, it works only on this Mac, needs a token, and Ikago shows when an
agent is using a tab.

## Questions

Open an issue on [GitHub](https://github.com/FraudMomo/Ikago/issues). Report security problems privately as described
in [SECURITY.md](SECURITY.md).
