# Builds

What changed in each release of Ikago, newest first. Add changes under **Unreleased** as they land;
`scripts/release.py` publishes that section as the release notes and moves it under the new version.

## Unreleased

## 0.14.1 — 2026-12-11

- **Export passwords straight to Apple Passwords.** Exporting from Settings ▸ Passwords now hands logins directly to Apple Passwords through macOS's built-in sheet—no plain-text `.csv` file on disk and no manual import step. You can also export all saved passwords at any time to catch any missed ones; Apple Passwords skips duplicates automatically.
- **View, copy, add, edit, and delete saved passwords.** Settings ▸ Passwords ▸ Saved now lets you click any login to inspect it, reveal or securely copy its password after Touch ID (auto-hiding after 30 seconds and clearing the clipboard after 60 seconds), add new logins with a strong-password generator, edit existing ones, and delete with confirmation.

## 0.14.0 — 2026-12-10

- **Common videos play in Chromium tabs, using your Mac's decoders.** Chromium tabs now play H.264, HEVC and AAC video and audio with the hardware decoders built into your Mac, for smoother playback and less battery use. The old "Translate X videos" setting is gone, since X's videos now just play.
- **Faster Chromium tabs.** Pages in Chromium tabs run about 10% faster.
- **Share your screen.** Video calls such as Google Meet can share a window or your whole screen: Ikago asks every time, then macOS lets you pick what to share.
- **Print and Save Page together.** ⌘P and ⌘S now open one unified Print & Save card: preview pages on the left with printer, copies, page range, orientation, paper size, scale, backgrounds, and headers and footers on the right — plus one-click Pages PDF and Single-Page PDF export, or switch to Save Page for Web Archive, HTML, text, and full-page images.
- **A new Customize panel for Ikago Home.** Clicking the customize button now opens an interactive panel with visual background previews, section toggles, and an inline greeting editor where you can pick your Mac's name, type a custom name live, or hide it.

## 0.13.0 — 2026-12-09

- **Reliable light and dark tab icons.** Tab icons now refresh right away when you switch between light and dark mode, monochrome icons stay legible on dark surfaces, and modern SVG icons styled on `:root` or with `light-dark()` render cleanly instead of blank.
- **Icon sidebar hover and quick actions.** Hovering any tile in the icon sidebar — including pinned tiles and circular Liquid Glass buttons — now highlights cleanly, with corner buttons to close a tab or separate a split view.
- **Agents spot clickable labels and click by position.** Agent outlines now include clickable controls styled with a pointer cursor without bloating the list, send full pointer and mouse events to parent handlers, and support clicking viewport coordinates directly when needed.
- **Agents reuse idle tabs and clean up after finishing.** Calling an agent back reuses its open tabs instead of duplicating them, hides finished Agents groups right away, and closes untouched tabs after five minutes while keeping any tab you clicked open.
- **Lower CPU when hovering the sidebar.** Magnify and the other icon sidebar effects no longer poll continuously while resting on a tab, and moving the pointer down the full sidebar avoids redrawing favicons and titles on every row.
- **Page-colored Top Tabs, group reveal, and cleaner splits.** With Match page color on (now also in Settings for Top Tabs), the active tab, address bar, bookmarks bar and split view bars in Top Tabs cleanly match each page's color with readable ink and rounded corners; opening a tab group brings its chip into view, and split tabs keep their close and separate buttons clear without overlapping.
- **Return switches to open tabs.** Pressing Return on any result marked Switch to Tab in the address bar or command bar now switches to that tab instead of opening a copy of it.
- **Cleaner entry into split view.** Entering split view no longer slides the page up from the bottom of the window.
- **Split view in the icon sidebar.** Split tabs in the icon sidebar now sit together inside one shared highlight, and clicking either icon switches to that pane.
- **Dragging in Magnify moves the real thing.** Dragging a tab or group from the icon sidebar with Magnify on now lifts the item itself, shown with its name, and scrolling under Magnify feels quicker.
- **Longer link previews in split view.** In a narrow pane the link preview starts wider, so more of the address shows.
- **Split view bars match each page.** With page-colored bars on, each split pane’s bar takes its own page’s color, also when Ikago is in dark mode.
- **Click a split view handle to focus.** Clicking the handle at the top of a split pane, or an empty part of its bar, now switches to that pane so you can type and scroll in it.
- **Link previews that stay out of your way.** The address of a link you point at now moves to the other corner when your pointer comes near it, waits a moment so it doesn’t flash as you sweep across links, keeps the site’s name whole when the address is long, and shows the full address if you stay on a link.
- **Better Magnify labels.** In the icon sidebar, the label of the tab you’re on now stands out with your accent color, the label under the pointer is clearly the strongest, and with Liquid Glass on the labels are clear glass instead of a grey frost with a dark edge. Scrolling the sidebar while pointing at it, the labels now move with their tabs.
- **Clearer group chips in Top Tabs.** A group’s icon now shows clearly on its colored chip, and the + for a new tab in the group stays while you move the pointer onto it.
- **Split view looks right in every layout.** With the address bar above the page in the Sidebar layout, each side of a split now has its own address bar, as in Top Tabs. In Top Tabs, split pages have rounded corners instead of square ones.
- **The address bar stands apart from the page.** A thin line now separates the address bar from the page below it, so a white page no longer blends into the bar in light mode.
- **Greeting and quote of the day on Ikago Home.** Customize ▸ Greeting shows a “Good morning” above or below the search field, and Quote of the Day adds a short quote at the bottom. With Favorites and Frequently Visited off, the search sits in the middle of the page.
- **Clearer Magnify in light mode.** With the standard colors in light mode, the icon sidebar’s Magnify labels are now a whiter frost that stands out from the page. Other colors, and dark mode, keep following your Space’s color.
- **Tab icons follow light and dark mode.** Sites with a separate icon for dark mode now show the right one on sleeping and pinned tabs as soon as you switch, without opening them.
- **New tab in a group.** Each tab group shows a + when you point at its header in the sidebar or its open label in Top Tabs; it opens a new tab inside that group. It is also in the group’s menu.
- **Touch ID beside Return.** In the saved logins and cards lists, the Touch ID mark now sits next to the Return key on the highlighted row, instead of in the list’s header.
- **Extensions reach their desktop apps in Chromium.** Extensions that work with an app on your Mac, such as a password manager, can now connect to it on Chromium tabs. Ikago picks up these connections when you import from a Chromium browser.
- **Print with a preview in Chromium.** Print (⌘P) on a Chromium tab now opens the print sheet on the window, with a preview of every page.
- **Sign in to password-protected sites.** Sites and proxies that ask for a name and password now show Ikago’s own sign-in sheet on both engines, instead of a separate window in Chromium or nothing at all in WebKit.
- **Import addresses and cards.** Importing from Chrome, Edge, Brave, Arc and other Chromium browsers now brings your saved addresses and payment cards; from Firefox, your saved addresses. Card numbers are sealed as soon as they arrive.
- **Close a pinned tab for good.** Closing a pinned tab still puts it to sleep and keeps it; closing it again once it is asleep removes it. ⌘⇧T brings it back, pinned where it was.
- **A Chats section for your AI chats.** Pinned tabs for ChatGPT, Claude, Gemini, Perplexity, Copilot, Le Chat and Ikago's Page Assistant can live in their own Chats section of the sidebar: right-click the tab and choose Add to Chats. The chats show as a compact list with each one's unread badge or the time you last used it; the pencil button starts a new chat on any of those sites. Click one to open it, drag them to reorder, and fold the section to its header, which then shows the total unread. Show Background in its menu puts the section on a soft card of its own. Drag the header, or use Move Up and Move Down in its menu, to put it above Essentials, below them (the default), above your tabs or at the bottom; Hide Chats Section leaves a thin line to bring it back. The icon sidebar shows the chats as a column of tiles under a Chats button, and Top Tabs shows them after your pinned tabs behind a Chats chip.
- **Watch a page for changes.** Right-click a tab and choose Watch for Changes to have Ikago reload it in the background every 5 minutes, 15 minutes, hour or day. When the text on the page changes (a price, a status, a ticket), the tab gets a dot until you open it; a small eye in the tab's hover card shows it is watched. A watched tab doesn't go to sleep, and nothing plays or takes focus while it checks. Stop Watching is in the same menu, and both are in the command bar.
- **Chat with your tabs.** The Page Assistant is now a conversation you can follow up on, beside the page. Ask about the page you're on, or add other open tabs with the + button to summarize or compare them; each tab shows as a chip you can remove, and tabs that are asleep offer a button to load them. Answers appear as they are written, link back to the tabs they came from and can be copied; long pages are shortened to fit the on-device model, and it says which. Drag the panel's edge to resize it, and right-click the assistant button to Pin as Tab, which keeps the same conversation in a tab. It stays off until you turn on Page assistance, runs on this Mac, reads tabs only when you ask, and keeps nothing once the window closes.
- **Bookmarks, Notes and the Page Assistant are easy to find.** New profiles show them together at the bottom of the sidebar and at the foot of the icon sidebar, or beside the address when it has a bar of its own (Top Tabs, or above the page). Right-click the Bookmarks, Notes, History or Downloads button and choose Pin as Tab to keep that page as a pinned tab; choosing it again shows the pinned tab. The command bar has Pin as Tab for each page too. Your own button layout stays as you set it, and all of them remain in the menus and the command bar.
- **Choose how much Liquid Glass.** Settings ▸ Appearance has a slider with five stops: Off, Tabs, Controls, Sidebar and Everywhere. Tabs puts glass on the sidebar's tabs alone (pinned tabs and the selected tab), Controls adds buttons and the address field, Sidebar adds the sidebar, icon rail and tab row, and Everywhere adds cards, prompts and dropdowns. The slider shows what each stop changes, and every window follows as you drag. Your current setting carries over.
- **Better notes.** Stick a note on a site (⌥⇧⌘J): a post-it you can drag, color and shrink to a small tab at the page's edge, which comes back whenever you return to that site, or only to that page. Quick Note (⌃⌘J) opens a post-it over the window to jot something down, which you can drag by its top edge and which opens where you left it; it is saved into Notes with the page's title and link, which a button at its foot unlinks or links again, and Esc closes it. Notes has its own menu in the menu bar, beside Bookmarks. The Notes page is now a board of colored cards you can search, filter by Space, site or #tag, edit in place and open the page from. Notes belong to the Space they were written in, and each Space's menu opens its notes. Your earlier note is still there.
- **Live folders.** A sidebar folder can fill itself from a website's feed (or a site's address, whose feed Ikago finds) or from GitHub: the pull requests you opened, the reviews waiting for you, or the issues assigned to you. Each entry becomes a tab, newest first, with a dot until you open it, and the folder shows how many are unread. It refreshes every 15 minutes, when you open the folder and from Refresh Now; if a refresh fails, a small warning says why. Make one from the Tab Groups menu or the command bar (New Live Folder…); right-click it to refresh, change its source or turn it back into a regular folder. A GitHub token is optional, for private repositories, and is kept encrypted on this Mac.
- **Many pinned tabs in the icon sidebar.** With more pinned tabs than fit, they scroll with faded edges instead of pushing the sidebar's buttons up behind the window controls, and your other tabs keep their room below.
- **Unread badges on tabs.** Tabs for chat and mail sites such as WhatsApp, Slack, Gmail and Discord show a small badge with the number of unread messages, or a dot when the site only says there's something new. It appears in the sidebar, the pinned tabs, the icon sidebar and Top Tabs, and goes away once you've read it.
- **Close button in the icon sidebar.** The red button above the icon sidebar closes the window again.
- **Swipe between Spaces, page by page.** A two-finger swipe over the sidebar now shows the next Space's tabs coming in beside your current ones as your fingers move, with its page sliding in beside the current page and its color blending in. Let go past a third of the way, or flick, to move there; otherwise everything slides back. At the first and last Space the tabs give a little instead of wrapping around. A hard flick moves at the pace of a normal one, and scrolling down a long tab list no longer switches Spaces by accident.
- **Groups as colored cards.** Settings ▸ Tab Groups has a new style, Card: each group and its tabs sit on one soft card of the group's color, with the group's name as a plain heading. Folders and Color pill are still there.
- **A lighter sidebar.** Pinned tiles, the selected tab and New Tab are quieter and lighter, and the selected tab sits on a soft shadow instead of an outline.
- **The address bar takes the page's color.** With the address above the page, the bar is the color the page asks for (its theme color) and its text and buttons follow, so the bar reads as the top of the page. Turn it off in Settings ▸ Layout ▸ Address Bar.
- **Fill a password with one touch.** In Ikago Passwords' list of logins, touch Touch ID while a login is highlighted, by pointing at it or with the arrow keys, and it fills right away. There's no need to press Return or click first.
- **One list under sign-in fields.** On Chromium pages, the browser's own list of values you typed before no longer appears on top of Ikago Passwords' list.
- **Import lists only browsers you have.** A browser that was never installed no longer shows up in Import just because another app left an empty folder for it.
- **Sleeping tabs remember where you were.** A tab that went to sleep to save memory now wakes with its Back and Forward history. More background tabs can sleep, including pages with embedded videos or editors, so Ikago uses less memory. A tab you've typed into stays awake until it moves to another page, so nothing you wrote is lost.
- **Less disk space.** Ikago now clears out files that content blockers left behind while updating their filter lists, which could grow past a gigabyte, and removes a deleted Space's website storage from disk.
- **Space name on switch.** Whenever you move to another Space, by clicking, a shortcut, a swipe or the menu, its icon and name appear for a moment in a small capsule at the top of the page, in the Space's colors. After a swipe it appears as soon as you let go.
- **Developer tools resize smoothly.** On Chromium pages, docked developer tools and the page now follow the divider and the window as you drag, instead of snapping back until you let go.
- **Reading List.** Save a page to read later with Bookmarks ▸ Add to Reading List (⌥⇧⌘D). Show Reading List (⌃⌘L) lists what you saved, unread first; opening a page marks it read, and each one can be marked unread again or removed. Every window shares the same list.
- **Find in all your tabs.** The find bar (⌘F) has an All Tabs button: it searches every tab in the window and lists the ones that match, with how many times and where. Choose one to go to that tab with the same search. Sleeping tabs are found by their title and address.
- **View Source.** View ▸ View Source (⌥⌘U) opens the page's source in a tab beside it, as the site sent it, with line numbers and colors. You can also type view-source: before an address.
- **Longer history.** Ikago now keeps up to 100,000 pages of history instead of the most recent 1,000, and imports up to 20,000 from another browser. History is saved in its own encrypted file, so a long history doesn't slow down saving your tabs, and the address bar and History page stay quick. Your existing history carries over.
- **Site icons take less room.** Icons of sites you haven't been back to in months are removed from disk; each comes back the next time you visit.
- **Deleting a Space keeps its notes.** Notes written in a Space you delete move to the Space you land on, instead of showing only under All Spaces.

## 0.12.2 — 2026-12-06

- **Cards and sheets take the pointer.** Pages no longer react to the pointer under a card, a sheet or Peek, so links don't light up and the cursor doesn't change behind them.
- **Lighter Performance Stats.** Performance Stats is one small card again and no longer slows the browser down while it's shown. The colored window-dragging areas are gone.
- **Cleaner Ikago Home.** Over a picture or the photo of the day, the tiles sit on a softly blurred panel, with no glow around icons, buttons or names, and the photo shows more clearly.
- **One background at a time.** Choosing Photo of the Day in Ikago Home's menu no longer leaves the previous background checked too.
- **No more beeps on pages.** Keys a page reacts to, like ← and → to seek a video, no longer play the system alert sound.
- **Swipe between Spaces in the icon sidebar.** The icons follow your fingers as they do in the full sidebar, and the page slides over to the new Space with them.
- **A fuller Bookmarks page.** Folders can be picked like bookmarks, together with them, to open, move or delete in one go, and a folder with things in it can be deleted after a check that says how many folders and bookmarks go with it. Folders show what they hold, a path at the top leads back to any level, rows have a ⋯ menu, and Delete, Return, Escape and ⌘A work on the list. Folders also offer Open All in Tabs and Sort by Name.

## 0.12.1 — 2026-12-05

- **Show Names after Magnify.** Switching from Magnify to Show Names or Full Sidebar no longer leaves the sidebar ignoring clicks, and resting on a tab there shows its card with the page preview and memory use.
- **Smoother icon sidebar.** Show Names, Full Sidebar and Magnify fade in and out over the icons instead of popping at the start or end.
- **Nothing cut off in the sidebar.** With many Spaces the bottom row scrolls with faded edges, the tab list fades out above the bottom controls, and long names fade instead of ending in "…".
- **Hidden pinned tabs and groups come back.** With Top Tabs, or with New Tab turned off, the sidebar always keeps a way to show them again, and the icon sidebar no longer shows a cut-off New Tab button.
- **Simpler Space colors.** Settings ▸ Appearance has one Space theme row: pick a preset, or set the light and dark colors with Ikago's color picker. Your colors now win over light and dark mode, with translucency and Liquid Glass too.
- **A shorter update card.** It fits narrower sidebars, and Settings ▸ About has a What's New button for the update on offer.

## 0.12.0 — 2026-12-05

- **Show Names on hover.** The icon sidebar widens to show tab, group and Space names. Show Names and Full Sidebar both use the same Liquid Glass selection as the docked sidebar and keep the page underneath from reacting to the pointer.
- **Smoother sidebar controls.** Pinned tabs and groups expand without overlapping open tabs. Tabs and buttons give clearer hover feedback, and the vertical traffic lights stay steady as you move between them.
- **More control over Liquid Glass.** Apply it everywhere or just to controls, with a solid sidebar and tab strip. Ikago Home’s tiles also read more clearly over background photos.
- **Choose what opens at startup.** Continue where you left off, open a new tab, or open specific pages. Start fresh closes unpinned tabs and keeps your pinned tabs.
- **Tidy up Spaces and groups.** Fold inactive Spaces into dots, hide all tab groups from one menu, and choose whether group pills show a colored edge.
- **Everyday controls within reach.** Add a Menu button with common commands and page zoom. The two address bar styles are now called **Address Field** and **Site and Title**.
- **Playback fixes.** Unmuting restores sound on players such as Apple Music. Pressing Escape exits video fullscreen while keeping the browser window fullscreen.

## 0.11.0 — 2026-12-03

- **A new look for Top Tabs:** the tabs sit just above the page, the active tab grows out of it, and the page runs to
  the window's edges with clean, rounded corners. Drag a group's chip to move the whole group.
- **Frosted cards and dialogs:** one corner shape across the app, and with Liquid Glass on, cards, prompts and menus
  let the page show through softly.
- **Photo of the day:** Ikago Home can show a new landscape photo every day, with the photographer's credit. Turn it on
  in Settings ▸ Tabs & Links.
- **Easier bookmarks:** a star in the address field bookmarks the page in one click, and bookmarks drag smoothly on
  Ikago Home and the Bookmarks page, into folders too.
- **Video that won't play:** when a Chromium page can't play a video or song, Ikago offers to open the site in WebKit.
  Engine by Site is also easier to read and search.
- **Agents in the background:** hide the Agents group while agents keep working; it fades away when they're done.
- **Updates on your terms:** updates download in the background and install when you restart or quit, never on their
  own.
- **Squashed some bugs:** buttons light up under the pointer right after launch, Home with your own colour no longer
  goes blank, the sidebar's media player stays while something plays, and scroll bars are whole again.

## 0.10.1 — 2026-12-03

- **Chromium 158.0.8127.108:** the latest security and stability fixes from the Chromium project.

## 0.10.0 — 2026-12-02

- Connect Claude, Claude Code and Codex in one click from Settings ▸ Agents. The Claude app can now use Ikago too.
- Agents read pages faster and fill in whole forms in one step. They work in their own "Agents" group, and a small card
  above the Spaces shows what they're doing.
- Drag Spaces and the buttons at the bottom of the sidebar to arrange them, and right-click a Space to create, edit
  or manage your Spaces.
- Each Space can open its pages in its own engine.
- Groups and Spaces share a new icon and color picker, with any emoji or a color of your own.
- Hide or show all groups from the space under Essentials, or fold them all at once.
- Hold ⌘ to see tab numbers; ⌘1–⌘9 switches to that tab.
- Ikago Home is cleaner, and its search field is now the address bar.
- Full screen is now the Mac's own, with its own Space and swiping between Desktops.
- A calmer look throughout: solid cards and prompts, shorter right-click menus with icons, and a card that shows
  what's new after an update.
- Exporting to Apple Passwords erases the file on its own once it's imported.
- Fixed: Minimize in the icon sidebar did nothing.
- Fixed: a page could stay cut off after resizing the window while the sidebar was moving.
- Fixed: cards in light mode had a faint dark edge.
- Fixed: the "up to date" note could hide an update that appeared right after it.

## 0.9.0 — 2026-11-30

- Opening the sidebar is smoother: the page now moves along with the sidebar's edge and settles when the motion ends,
  instead of jumping a moment after it.
- The sidebar now slides in from the window's edge and slides out the same way, as one panel, and the traffic lights
  travel with it instead of jumping and fading. With Reduce Motion on, it cross-fades.
- Switching between the icon sidebar and the full sidebar, the traffic lights glide between the column and the row, as
  they do when the icon sidebar expands on hover. Showing, hiding and switching the sidebar all move on the same curve,
  and its contents, buttons and the address ease in and out instead of popping.
- The address in the sidebar and the address in a bar above the page (or with Top Tabs) each keep their own button
  layout: moving the address brings back the buttons you set for that place. New installs start with Back, Forward and
  Reload beside the address wherever it is.
- Performance Stats also shows what moves the window at its top: empty space in blue, the page's edge in orange.
- Moving the window from the top is more precise. With the address in the sidebar, a thin line along the top of the
  page moves it, on Chromium pages too, which moved it from as far down as the sidebar's top row. With the address bar
  above the page, only the bar moves it.
- Fixed the sidebar losing its side margins at narrow widths.
- Magnify in the icon sidebar now works right after you turn it on, and on every icon of a group you open, without
  skipping any, and a group's colour no longer brightens when Magnify opens. The icon sidebar's buttons grow under the
  pointer too.
- Settings ▸ Passwords now shows the blue dot on the Saved tab too, where the passwords waiting for Apple Passwords
  are. The menu beside Export All has Ignore This Time, which hides the dots until you save a new or changed password.
- Fixed Chromium pages losing a little more of their top each time the address bar moved between the sidebar and above
  the page.

## 0.8.2 — 2026-11-28

- Fixed a crash when pressing a keyboard shortcut with bookmark folders saved.
- Bookmarks no longer rebuild for keyboard shortcut lookup.
- Long bookmark folder names no longer block session saves.
- Ikago exports keep their full bookmark folder paths when re-imported.
- Deeply nested tab groups stay visible and reachable in the sidebar.

## 0.8.1 — 2026-11-28

- **More places for your buttons:** beside the traffic lights, at the top of the icons-only sidebar, and left or
  right of the address bar above the page.
- **Faster fixes:** Ikago now checks for updates twice a day.
- **A new icon:** Ikago has a fresh look in the Dock.
- **New Ikago Home backgrounds:** pick Deep Sea or Dusk from Customize on Ikago Home.
- **Simpler Settings:** the new Layout page has everything about where tabs, the sidebar, the address bar and
  buttons go, and Appearance is just colors and materials.
- **Squashed some bugs:** Chromium no longer crashes on sites that offer "Sign in with Google" while you're signed in
  to Google, or when a site's sign-in box was still open. That sign-in box now stays on its window, and sites see
  digital ID and Bluetooth, USB, serial and HID devices as unavailable, as in Safari, instead of waiting for a
  prompt that never came. Magnify in the icon sidebar now works for groups and tabs, not just pinned tabs.
- **Safer restarts:** if Ikago closes unexpectedly, your tabs come back without loading, so a page that caused it
  can't close Ikago again. Open each one when you're ready.

## 0.8.0 — 2026-11-28

- **Ikago Home:** a new start page with your bookmarks and favorite sites, and a background of your choice.
- **Passwords and autofill:** Ikago suggests strong passwords and fills in your addresses and cards.
- **AI agents:** let an AI assistant browse for you, in its own tabs where you can watch, only on sites you allow.
- **Your shortcuts:** change any keyboard shortcut. The command bar is now ⇧⌘K.
- **A cleaner sidebar:** put groups anywhere among your tabs, hide the ones you don't need, and keep Essentials in
  view while you scroll.
- **Address bar above the page:** in the Sidebar layout, if you prefer it there.
- **Simpler design:** we removed some rarely used looks and options, so Ikago feels cleaner and more consistent, with
  fewer settings to think about.
- **Window management:** Fill, Center and Move & Resize from the Window menu, like any Mac app.
- **Crash reports, your call:** if Ikago closes unexpectedly, it asks before saving a report you can send us.
- **Squashed bugs:** lots of fixes for crashes, dragging tabs and importing from other browsers, plus no more 100-tab
  limit.

## 0.7.2 — 2026-11-25

- **Chromium 158.0.8127.89:** the latest security and stability fixes from the Chromium project.

## 0.7.1 — 2026-11-21

- **Chromium 158:** the Chromium engine is updated to Chromium 158 with its latest security fixes. Picture in
  Picture works again with it.
- **Icon sidebar on hover:** Magnify now shows the tab under the pointer as a row with its name, with the tabs
  around it smaller, like a carousel. Expand no longer gets stuck open or half open, keeps the window buttons
  usable, and stops the page underneath from reacting. Both now have close and mute buttons on their tab rows.
- **Icon sidebar:** tabs are in the same order as in the full sidebar, and the sidebar that slides in is easier to
  read over busy pages.
- **Reliability:** behind-the-scenes fixes so automatic Chromium updates reach you without failing.

## 0.7.0 — 2026-11-19

- **Top Tabs:** the Sidebar + Tabs layout is now called Top Tabs. Tab groups show as chips in the tab row, in their
  color, and can be hidden without deleting them (Hide Group in any group menu). Three address bar styles (Centered,
  Full Width, and Page Title, which shows the site and the page's title), pinned tabs can lead the tab row,
  and the hidden sidebar can slide in at the window's edge. In split view each pane has its own small bar with back,
  forward, reload, its address and close. The tab row no longer rubber-bands when its tabs fit, and the + sits closer
  to the tabs with a small divider.
- **Icon sidebar on hover** (Settings ▸ Appearance ▸ Layout): Magnify reaches the rows near the pointer out with
  their names, like the Dock, and a click on a group opens a card beside the sidebar with its tabs and nested groups.
  Expand widens the icon sidebar itself to show each row's name.
- **Essentials:** one Show essentials switch for every layout; the tab menu pins a tab as a row or adds it to
  essentials. Pinned tabs show in one place only.
- **Groups and Spaces:** drag a group's header to reorder it, nest it, take it out or move it to another Space. Move a
  group, or several selected tabs, to another Space from their menus. The Space swipe follows your fingers.
- **Permissions:** sites ask in Ikago's own prompt over the page, once even when they ask twice. Every permission a
  site can request (camera, microphone, location, notifications, clipboard, files, MIDI, the local network and more)
  can be allowed once, for a day or always, or blocked. The site card lists only what the site has asked for.
- **Save Page** (⌘S): save a page as a web archive, HTML, text, a PDF in pages or one long page, or an image of the
  whole page or what's on screen (PNG or JPEG), or copy it.
- **Find in page:** "N of M", Match Case, match marks on the scroll bar, and a separate search for each tab.
- **Tabs:** closing a window remembers it whole, so ⇧⌘T brings it back with all its tabs and groups. Untouched new
  tabs aren't reopened. Long titles fade out instead of ending in "…".
- **Import and export:** export bookmarks, history and passwords for other browsers, or all of them as one archive,
  and import those archives back.
- **Bookmarks:** select several bookmarks like in Finder, then move or delete them together.
- **Settings:** settings that don't apply to your layout are hidden instead of dimmed, and appearance options show a
  drawing of what they do. Remove Chromium (General ▸ Advanced) deletes its data and turns it off.
- **Performance:** showing, hiding or shrinking the sidebar resizes the page once instead of on every frame.
- **Fixes:** a new tab's address is kept when you press Return right after ⌘T. DuckDuckGo no longer opens unless it's
  your choice. Adding a login you already saved no longer duplicates it. Back through restored history no longer
  adds a duplicate entry.


## 0.6.1 — 2026-11-18

- **Chromium 156.0.8078.100:** the latest security and stability fixes from the Chromium project.

## 0.6.0 — 2026-11-17

- **Bookmarks:** the Bookmarks menu in the menu bar lists your bookmarks, with folders as submenus. Sidebar + Tabs
  has a bookmarks bar under the address (⇧⌘B), with folders as menus. Large collections stay fast.
- **Import:** bookmarks keep their folders, inside an "Imported from …" folder. Safari's open tabs and Tab Groups and
  its website logins come across too (Full Disk Access needed). Import works while the other browser is open, and
  Import Again moves bookmarks from earlier imports into their folders without making copies.
- **Find in page:** a new find bar with Highlight All and a match count. Esc closes it from anywhere and clears every
  highlight, and ⌘F always puts the cursor in it.
- **Extensions:** an extension asking to read a website shows Ikago's own card instead of a system alert, over the
  page that asked in split view. "Allow on Every Website" is a proper button. An error an extension reports while
  running (such as Momentum's "Message to service worker timed out") no longer looks like a failed install, and
  Restart in Settings ▸ Extensions starts it fresh.
- **Sidebar:** a slim scroll bar beside the tab list, and Keep pinned tabs and groups in view (Settings ▸ Sidebar).
  The Space header and shortcuts are customizable: show or hide the Space name, choose the rows (Assistant,
  Bookmarks, History, Downloads, Notes, Performance, Settings) and put the pinned-tab grid above or below them.
  Toolbar buttons that don't fit get smaller and then move into a More menu instead of dropping to a second row.
- **Tabs:** ⇧⌘T brings back several closed tabs in their order and places. A closing tab in the tab row fades out
  instead of sliding over its neighbour. A Space without tabs shows a start screen with recent sites.
- **Passwords:** Settings ▸ Passwords shows how many passwords are only in Ikago and not yet in Apple Passwords
  (iCloud Keychain), with a blue dot. Export all of them or choose which, and a weekly reminder offers it until you
  do (Not Now, or Don't Remind Me).
- **Performance:** a new Settings page for memory and the performance monitor. Three memory modes like Chrome's
  Memory Saver and Edge's sleeping tabs:
  Conservative puts unused background tabs to sleep after 30 minutes, Balanced after 2 hours (new profiles), and
  Responsive only when macOS runs short of memory. Playing, loading and visible tabs never sleep.
- **Updates:** an update you dismissed with Later stays in Settings ▸ About ("Ikago X is available"), with a blue
  dot, until you install it.
- **Toolbar:** in Sidebar + Tabs, controls can sit at the window's edges or right beside the address on either side
  (Settings ▸ Sidebar & Toolbar ▸ Toolbar). In the sidebar's top row, the center controls no longer overlap the
  others.
- **Fixes:** files dropped on a page reach its upload area instead of opening in a tab. Suggestions no longer show
  another website's icon; icons saved under the wrong site are cleared once and come back from their own sites. The address bar height in Sidebar + Tabs is a slider.

## 0.5.1 — 2026-11-17

- **Download needed:** copies before 0.5.1 can't install this update by themselves.
  [Download Ikago 0.5.1 from GitHub](https://github.com/FraudMomo/Ikago/releases/latest), open the DMG and drag
  Ikago to Applications to replace your copy. Your tabs and data stay, and later updates install by themselves.
- **Updates:** updates install again. macOS kept Sparkle's installer out of Ikago's protected storage, so updates
  downloaded and then stopped with "An error occurred while starting the installer".

## 0.5.0 — 2026-11-17

- **Downloads:** Download Image and Download Linked File in a page's menu work again with WebKit, and Chromium pages
  have them too.
- **Sidebar + Tabs:** the toolbar has its own controls, separate from the sidebar's: Settings ▸ Sidebar & Toolbar ▸
  Toolbar places them left or right of the address, and sets the bar's height (Compact, Standard or Large). Pinned
  tabs lead the tab row as icons when the icon sidebar is hidden, so the tabs no longer depend on it.
- **Icons-only sidebar:** choose the controls at its foot, such as Downloads in place of the sidebar button.
  Downloads appear there by themselves while there are any.
- **Address field:** Reload and the site and extensions button can leave the address field, and Site & Extensions is
  a control you can place in any toolbar.

## 0.4.1 — 2026-11-16

- **Updates:** updates now install after downloading; before, macOS stopped the installer and showed "Update Error!".
  Copies from before 0.4.1 can't update themselves: download 0.4.1 once from GitHub, and later updates install by
  themselves. Release notes in the update card keep each change on one line.

## 0.4.0 — 2026-11-16

- **Passwords:** the key and the login list now show reliably: in fields inside web components, in fields a page
  focuses as it loads, in sign-in dialogs, in fields found by their placeholder or label ("Email or phone"), and in
  fields that are still animating in. A click in a sign-in frame lists its logins too.
- **Moving the window:** Settings ▸ Appearance ▸ Layout ▸ Moving the Window. In the Sidebar layout, choose Press and
  Hold or a Drop-Down Header at the top of the page, how far down the edge reaches, and whether a double-click zooms
  the window, or turn it off. Sidebar + Tabs moves the window from its tab row.
- **Look:** the selected tab stands out in dark mode, the icon rail in Sidebar + Tabs is part of the window, and
  grouped toolbar buttons no longer turn into separate glass circles.

## 0.3.0 — 2026-11-16

The first public build: a native macOS browser with Spaces, split view, extensions and a choice of WebKit or
Chromium. Signed, notarized and updated over the air.

- **Browsing:** Spaces, tab groups, pinned tabs, bookmarks, Peek and split view with up to four pages
- **Your engine:** WebKit or Chromium as the default, with per-site rules
- **Reader, translation and saving:** Reader mode, whole-page translation on your Mac, and Save Page As (web archive
  or PDF)
- **Web apps:** add any site to Applications as its own window
- **Notifications:** websites can notify you through macOS, with Ask, Allow or Block per site
- **Extensions:** Chrome Web Store and Safari extensions, with a choice of which websites each one may read
- **Passwords:** a Touch ID–protected vault that offers to save and update logins, and exports to Apple Passwords
- **Continuity:** tabs from Safari on your other devices, and Handoff
- **Privacy:** isolated Space storage, tracker blocking, HTTPS by default and private windows
