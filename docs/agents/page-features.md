# Page features

A map of the features around the page. Each one works on both engines unless it says otherwise.

## How it's built

- **Address bar and command bar.** `CommandPaletteModel` drives every address style. `OmniboxEngine` ranks
  suggestions on Chromium's relevance scale. The field is AppKit (`AddressTextField`). Commands and settings are
  results too (`PaletteActionCatalog`). Remote suggestions are opt-in and use cookie-free sessions.
  Above the page, Address Field shows the URL and Site and Title reveals it on hover.
  Sidebar and Top Tabs remember their address styles independently.
- **Peek** (`LivePeekPanel`): a link in a floating card over the window. Keeping it moves the same live page into a
  tab without reloading. `LinkPeek` decides which clicks peek.
- **Find** (`FindBarModel`): per tab. Chromium counts matches itself; on WebKit `FindHighlights` counts and marks them.
- **Reader** (`ReaderScript`, `ReaderOverlay`): rebuilds the article from an allow-list of tags into a web view that runs
  no scripts.
- **Translation:** Apple's Translation framework, on device. It runs only from a view, so `TranslationHost` owns the
  task.
- **Link status** (`LinkStatusView`, on each pane's host, from `LinkHoverMonitor` on WebKit and `OnStatusMessage` on
  Chromium): the hovered link's address in a pill at a bottom corner. It waits 80 ms before showing and 0.25 s after the
  link is left, starts at a third of a wide page (60 % of a narrow one such as a split pane, up to 480 pt) and widens to the whole address after 1.6 s on one link, keeps the site
  whole when shortening, and moves to the other corner (or sinks below the page's edge) when the pointer comes within
  20 pt. It follows the pointer through a local mouse-moved monitor only while shown. The address is never decoded.
- **Save Page** (`SavePageSheet`, `WebTab.exportPage`): document, PDF or image, from each engine's own export.
- **Print** (`PrintPageSheet`, `PrintJob`, `PagePrinter`): Save Page's sibling card. Preview (PDFKit) beside the choices; layout
  choices have the engine draw again (`WebTab.exportPDF`), range and headers only finish its pages (`PrintPDF.finish`).
  Print, Save as PDF and Show System Dialog use the pages the preview shows. One card per window, and it replaces Save
  Page rather than stacking. The last choices are kept for the session (`PrintPageSheet.lastOptions`). How it is
  built per engine: engines.md ▸ Printing.
- **Notifications:** a page-world shim stands in for `Notification`; the site's saved permission decides, and
  `UNUserNotificationCenter` delivers.
- **Web apps** (`WebApp`, `WebAppLauncher`): a launcher in ~/Applications that opens a sidebar-less Ikago window.
- **Downloads.** `DownloadCenter` owns progress and cancellation; `DownloadHistoryStore` saves history with a backup.
- **Media island** (`SidebarMediaPlayer`): the playing tab's controls in the sidebar. It stays while its media plays;
  only media left paused puts it away after 30 s. A tab's sound (`isPlayingAudio`, `playback`) belongs to its current
  page: `TabController.attach` clears it for the page coming in (an engine switch parks the old page with its delegate
  gone, so it can't report the stop), and closing clears it.
- **Memory.** `TabMemoryManagement` puts background tabs to sleep under macOS memory pressure and after a time
  (Conservative 30 min, Balanced 2 h, Responsive never), least recently used first, never by RAM quota. Both paths go
  through `sleep(_:level:idle:)`: `eligible` (not visible, playing, capturing, watched, pinned-protected, excepted,
  inspected or agent-driven), then `TabController.canReleaseMemory`, then `recordHistory` so the tab wakes with Back
  and Forward (`TabHistory`: WebKit's `interactionState`, Chromium's saved addresses). A page stays awake once the
  person typed into it (`TypedInput`: a trusted `input`/`change` in any frame, heard in Ikago's isolated world and
  forgotten on the next main-frame commit) or while a field it can read holds a changed value. Frames of other sites
  don't keep a page awake on their own. Private tabs with history, and history that crosses engines, stay awake:
  neither can be given back. `resourcechecks` covers it.
- **Performance tools:** View ▸ Performance Stats (`PerformanceOverlay`) and `ikago://performance`.
- **Page assistance** (`UI/Overlays/Assistant/`, Apple's on-device Foundation Models, off by default: Settings ▸ General).
  One `AssistantChat` per window (`ChromeModel.assistant`, memory only, never saved) is shown by the resizable
  `AssistantPanel` (width in `ChromeModel.assistantWidth`) and by the pinnable `ikago://assistant` tab
  (`AssistantPage`), both through `AssistantChatView`; the panel stays closed while the Assistant tab is in front.
  Context: the tab in front (`follow`, never the assistant's own page) unless its chip is removed, plus up to
  `AssistantBudget.maxTabs` added tabs. Each question reads every context tab through `AssistantTabReading`
  (`BrowserWindowController.readTab`: the engine's isolated world, a constant script, no form values; a tab with no page
  is `.needsLoading`, and its chip offers `loadTab`). `AssistantPrompt` fits the texts to the model's roughly 4,000-token
  window (`AssistantBudget`: pages share 6,000 characters, the conversation 2,000) and notes what was shortened. Every
  question gets a fresh `LanguageModelSession` given the pages and the latest turns as text, so a long conversation
  can't outgrow the window; answers stream (`AssistantLanguageModel`, the seam checks replace with
  `ScriptedAssistantModel`). Links the model writes are shown as plain text. Nothing is read with the opt-in off
  (`readTab` refuses; turning it off clears the conversation). `assistantchatchecks`, `pinassistantchecks`.
- **Home** (`ikago://home`, `HomePage`): the new-tab page.
- **Home's order.** Favorites tiles and the Bookmarks page's rows move in place (`BookmarkReorder`, not system drag):
  the dragged item follows the pointer by offset and the others of its kind slide into the places they would take;
  over a folder (a dragged folder: its middle only) it goes in, over the folder heading or Back (`bookmarkReorderUp`)
  up a level. Items keep their layout during a drag, so the places measured at its start stay true: Home's grid is a
  non-lazy `TileGrid` for that reason, and the page's panel doesn't clip (`PageSection(clips: false)`) so a row can
  reach Back. Near the scroll view's edges `DragAutoscroll` scrolls; `scrollTo(y:)` counts from the content's top while
  `ScrollGeometry.contentOffset` includes the toolbar's inset. Search results only go into folders. Drops from outside
  (Bookmarks Bar items as `BookmarkDrag`, tabs) go last, or into a folder (`bookmarkDropInto`); their types must be
  declared in Info.plist's `UTExportedTypeDeclarations`, or they match no drop target. The sections swap by heading drag
  or menu (`homeFrequentFirst`).
  `placeBookmark`/`placeBookmarkFolder` order `bookmarks`/`bookmarkFolders` in place, the order every list shows, and
  never move a folder into itself. Tiles ask `FaviconView` without an icon
  address: the site's remembered icon wins over the guessed `/favicon.ico`, which is fetched only when none is saved.
- **Home greeting and quote** (`HomeGreeting`): Customize turns on a greeting for the time of day, above or below the
  search field, with macOS's first name for the person unless Greeting Name says otherwise (`homeGreetingName` typed
  through the window's `TextPrompt`, or `homeGreetingHidesName`; `HomeGreeting.name(for:)` resolves it, both unset is
  the Mac's name), and a quote of the day (Ikago's own public-domain list, by day
  number) small at the foot, clear of the photo credit and Customize. Both are off while unset. With no tiles to show
  the search and greeting sit in the middle. `homegreeting:` (driver), `homegreetingchecks`.
- **Light and dark icons.** `FaviconScript` answers with the icon for Ikago's mode and the other mode's; the tab keeps
  both under per-mode page keys (`FaviconCache.modeImage`), so a sleeping or pinned tab switches with the mode without
  waking. `FaviconView` uses the page's own icon for the mode before fetching. `faviconappearancechecks`.
- **Bookmarks page** (`ikago://bookmarks`, `UI/Pages/Bookmarks/`). Rows are folders then bookmarks (`BookmarkListRow`: a
  pick mark while selecting, a ⋯ menu on hover that is the right-click menu, a folder's contents counted under its name).
  Inside a folder a breadcrumb (`BookmarkBreadcrumb`) leads back to any level; Back stays the drop target for moving up.
  The selection is a `BookmarkSelection` of `BookmarkItem`s, folders and bookmarks together (Finder's rules: Shift range,
  ⌘ toggle, Select mode). Keys work while the list has focus (set by a click): Delete, Return, Escape (by the typed
  character: `KeyEquivalent.delete` didn't match a real Delete) and ⌘A (`onCommand(selectAll)`). Batch actions live in
  `BrowserState+BookmarkItems.swift`: `bookmarkReach` (a folder covers its subfolders and every bookmark inside),
  `removeBookmarkItems`, `moveBookmarkItems` (all or nothing: a folder never goes into itself or a folder of its own, nor
  deeper than the tree allows; a bookmark picked with its folder stays in it), `sortBookmarkFolder`. Deleting goes
  through `BrowserCommands.deleteBookmarkItems`, which asks with the counts ("Delete 4 Folders and 5 Bookmarks?") unless it
  is one bookmark or one empty folder; every surface's folder menu (`BookmarkFolderContextMenu`) uses it, and keeps
  "Remove Folder, Keep Bookmarks". `openBookmarks` asks above 20 tabs. `bookmarkschecks` drives the page with
  synthetic clicks (`recordLayout` names) and keys, and `bookmarkschecks:<dir>` saves light and dark screenshots.
- **Bookmark star** (`BookmarkStarButton`): last in the address field in every layout, gold when the page is bookmarked,
  shown on hover otherwise.
- **Home over a picture** (the photo of the day, a built-in background or the person's image): the search field is frosted and the sections sit on one panel (`homeFrost`, `homePanel`) with a little blur (a thin material, a light or dark tint and a hairline), so the picture stays itself behind it. Nothing on Home has a shadow or a glow: on the panel the tiles are flat tints (no glass, no frost), and the names read on the panel's ground. The photo of the day lies under a light wash, a little darker at the bottom for its credit. Off the panel, with Liquid Glass on, the search field and the corner button are glass (`HomeFrosted`). Customize's backgrounds are one choice with one checkmark (`BackgroundChoice`): choosing one clears the others.
- **Home photo of the day** (`Browser/Home/`, off by default, Settings ▸ Tabs & Links ▸ New Tab and Customize ▸ Background,
  `BrowserPreferences.homePhoto`). Source: Commons' featured landscape pictures. `HomePhotoSource` builds the request and
  reads the answer, `HomePhotoNetwork` is the polite client, `HomePhotoStore` owns the cache and the day, `HomePhoto` is
  the one decoded image every Home tab draws, `HomePhotoViews` the layer and the credit.
  - *Request budget.* One API call returns 50 files and yields about 20 to 30 usable photos, one per day, so a call comes
    about every three to four weeks, plus one image download a day (tomorrow's is fetched ahead, background priority, not
    on an expensive network). Turning the switch on costs one call and two downloads.
  - *Requests.* Own ephemeral session: no cookies, credentials or cache, no Low Data Mode, one connection, redirects only
    to allowed origins, a User-Agent `Ikago/<version> (https://github.com/FraudMomo/Ikago)`, `maxlag=5`. Only
    `commons.wikimedia.org` (API), `thumb.wikimedia.org` (scaled thumbnails) and `upload.wikimedia.org` (a photo narrower
    than the width asked for comes unscaled from there) are contacted, over HTTPS; every address in an answer is checked.
    The thumbnail address is always the one the API returned (Wikimedia serves only standard widths);
    1920 is asked for when the biggest screen is up to 1920 px wide, else 3840.
  - *Cache* (`HomePhoto/` beside the session, plain files, public data): `state.json` with the candidates left, the API's
    continuation (sent back whole, with `continue`), today's and tomorrow's photo and the backoff, plus those two photos.
    Candidates are shuffled when a batch arrives; the very first batch starts at a random letter
    (`gcmstartsortkeyprefix`, one request, no skipping). At the category's end the next batch starts from the top. Anything
    else in the folder is deleted. Turning the switch off deletes the whole folder.
  - *Filter.* JPEG or PNG, width at least 1920, ratio 1.3 to 2.4, a non-empty artist that isn't a credit table, and a file
    page on Commons; a photo served unscaled has to be 12 MB or less; a download is capped at 24 MB, and must decode as a
    JPEG or PNG. Every number from the answer goes through `HomePhotoSource.integer` before it is an `Int`.
  - *Rotation.* The day is the local calendar day. The first Home view of a day (or the day-change notification while one
    is open) promotes tomorrow's photo and fetches the next; nothing is fetched while no Home page was opened. Whatever
    fails, the last good photo stays; with none, Home looks as without the feature.
  - *Backoff.* A refusal (429, 5xx, maxlag, no answer) waits 5 s, doubling to an hour, or the longer `Retry-After`
    (bounded to a day); kept in `state.json`. A missing photo (404) is skipped without waiting.
  - *Decoding.* ImageIO scales the file to the biggest screen's long side (at most 3840) off the main thread; one image is
    shared by all tabs and windows. Private windows show it but never fetch.
  - *Credit.* "Photo: artist · licence" at Home's bottom left: the artist part opens the Commons page in a new tab, the
    licence its text (known hosts only). Artist HTML is turned into plain text by `HomePhotoSource.plainText` (never the
    system's HTML import, which starts WebKit). Over the photo Home's ink is light in both modes (`Palette.overPhoto`).
  - *Checks:* `homephotochecks:<fixture base>/home-photo` (fixture server `scripts/home_photo_fixture.py`); the debug
    build reads `IKAGO_HOME_PHOTO_BASE` to point everything at it. `parserfuzzchecks` covers the answer, the HTML and
    `Retry-After`.

## Notes

One model (`Note`, `Browser/Notes/`): a card on the board, a quick note and a post-it stuck on a site are the same note,
told apart by optional fields (`space`, `url`/`title`, `sticky`). `NotesStore` (one per profile, a throwaway one per
private window) holds them and saves `Notes.sealed` through `SealedStorage` 350 ms after a change; `NoteFile` is the
format (JSON starting `{"notes":`, written sorted) and also reads the older file, which was one block of plain text:
that loads as one note (`NoteFile.legacyID`) and the file stays as it was until something changes. A damaged file of
the new format throws (the store shows Retry and stays read-only), never read as the old text. Every `Note` field
decodes as optional, and sticky numbers are clamped (`StickyPlacement.checked`); `parserfuzzchecks` has a seed.

- **Notes page** (`ikago://notes`, `UI/Pages/Notes/`): a normal tab (one per Space, `openPage`), not an overlay. It opens
  on its tab's Space (`NoteFilter.space`: that Space's notes plus notes with no Space); "All Spaces" shows the rest.
  `NoteFilter` is the whole filter (Space, site, `#tag`, search words) and is what the checks drive. Tags are words
  starting `#` (`Note.tags`); links and tags in a card are links (`NoteText`, tags use the `ikago-note-tag` scheme).
  Spaces' menus (`SpaceContextMenu`, `SpaceMenu`) have Notes in This Space (`openNotes(in:)`).
- **Sticky notes** (`StickyNotesLayer` overlays the page card in `BrowserRootView.pageView`, above both engines; never in
  the page's DOM): matched per origin, or per exact page (`StickyPlacement.wholeSite`, `Note.isStuck`). The place is two
  fractions of the room the page area leaves the note (`StickyLayout`), so it survives resizes; collapsed, it is a tab on
  the nearer edge. The layer draws and catches nothing itself: only a note's own shape (`contentShape`) takes the pointer
  (`noteschecks` hit-tests beside and inside it). ⌥⇧⌘J (Stick Note on This Site) makes one and gives it the keyboard
  (`ChromeModel.focusStickyID`).
- **Quick note** (⌃⌘J, `QuickNoteCard`, `ChromeModel.quickNote`): a post-it like the stuck notes (their paper, colored
  top strip and buttons), never a card. Dragged by its strip within the window; where it was left
  (`ChromeModel.quickNoteOffset`) is where it opens next. Its whole shape takes the pointer (`overlayhoverchecks` covers
  it and a stuck note). Nothing is saved until something is typed; it then follows every edit; Esc (`onKeyPress`)
  closes it and an empty one is dropped. It records the page's address without its fragment, the title and the Space. Its foot shows the linked page and
  Unlink / Link to Page; unlinked, it keeps no address (the saved note follows). Its placeholder sits where a
  `TextEditor` draws its first line (`NoteColor.editorInset`).
- **The Notes menu** (beside Bookmarks): Quick Note, Stick Note on This Site, Show All Notes. They were in History,
  where nobody looked for things they keep.
- Notes in a private window stay in memory (`NotesStore.closePrivate`), stuck notes included.
- Known limit: in split view a sticky note is placed over the whole page area, not over one pane.

## Agent tools

How the agent tools (`Agent/AgentTools`, the page script in `AgentPage*.swift`) answer, built for the fewest turns and
the least context over a whole task, not the smallest single reply. Every answer is text with refs (`e12`), or only
what changed, never HTML.

- **Outline is a map.** Within half a screen of the viewport it is full detail. Elsewhere it lists landmarks, headings
  (with refs) and fields and buttons, and counts the links and text it leaves out after the section they sit under
  (`heading2 "History" (14 links, 3 paragraphs)`). `all` is full detail everywhere, `ref` one part, and a heading's ref
  is its section. Lists cap at 12 items (table rows 30) with the list's ref; the line limit is 400.
- **Prose is a line.** A paragraph, item or cell made only of inline elements is one `text` line with its links as
  `[e15 name]`; a table row of such cells is one `row` line. A block of only links is listed as links.
- **Find searches text.** Controls and headings by name (exact first), then text blocks, with the section each is in;
  open shadow roots included. **Read** with a heading's ref returns that section, capped at 20000 characters.
- **Fill** sets several fields and clicks submit in one call. Every field is checked before any is changed, so a
  password or card field, a stale ref or a missing option refuses the whole call; the submit click is judged like any
  click. Actions answer with one diff of the lines the last outline held (`~ changed`, `+ added`, `- removed`).
- **Controls & clicking.** `isControl` detects explicit `onclick` and non-structural `cursor: pointer` elements without `tabIndex >= 0`, skipping inherited-pointer children, clickable ancestors, wrappers holding real controls, and oversized/empty text so outlines stay compact. `click` accepts either a `ref` or mutually exclusive viewport coordinates `(x, y)` (validated against viewport bounds and consequential-action checks), highlights the target, and delivers full `pointer`/`mouse` events at those coordinates.
- **Done & tab reuse.** `done` (no arguments) releases the agent's tabs and immediately tucks the Agents group away unless the person is viewing one of its tabs (`AgentActivity.finishActing` / `AgentWindDown`), while keeping the connection alive. `tabs` keeps listing still-open owned tabs as `[agent, idle]`, so passing their alias to tools (`navigate`, `outline`, etc.) re-adopts the tab and reopens the Agents group instead of duplicating it. Unless the person clicked/focused a tab (`AgentWindDown.markUserTouched`), untouched agent tabs close automatically after 5 minutes (`AgentWindDown.closeAfter`). Stopped tabs (`activity.stop`) cannot be silently re-adopted.
- Counts and landmark lines are left out of that diff. Measure outline sizes and whole tasks with `scripts/agent_eval.py`
  before and after changing any of this.

## Traps

- **Typing right after ⌘L or ⌘T never loses letters:** early keys go to the field (`BrowserWindow.typeAhead`), and it
  selects all only while nothing is typed.
- **While the address is being edited, the page must not take focus** (`shouldFocusPage`).
- **A pinned tab never navigates away from the address bar:** searches from it open a new tab.
- **Peek on Chromium:** while the card grows the page keeps its final size and only its origin moves, and it moves
  straight into the tab's view. Otherwise Chromium's layers drift.
- **Reader's and other pills near the title bar** need `safeAreaRegions = []`.
- **Import `Translation` with `@preconcurrency`;** its session isn't `Sendable`.
- **Save Page on WebKit:** a print operation hangs without its sheet, so paged PDF is built from `createPDF` slices
  (`WebTab.exportPDF`, shared with the Print card).
- **Clearing download history never deletes files.**
- **Delayed previews and Peek never wake unloaded tabs.**
- **Page assistance** reads the page only on an explicit request. Page content is untrusted data, and it has no
  browser tools.

- **View Source** (⌥⌘U, `PageSource`) opens a tab beside the page at `view-source:` and its address. Chromium shows
  those itself (the bridge reports the entry's display URL, since the frame's is the page's own). WebKit has no view of
  its own: `ViewSourceSchemeHandler` serves `PageSource.document`, the source numbered and colored under a policy that
  runs nothing. The source is what the tab received (`pageSource()`: Chromium's frame source, WebKit's main resource
  through SPI); typed or reloaded, the page is fetched again with the Space's cookies. Pages can't navigate to
  `view-source:`. `viewsourcechecks` runs on either engine.
- **Find in All Tabs** (the find bar's stacked-tabs toggle, `TabFinder`) searches every tab of the window a moment
  after typing stops: awake pages in an isolated world (the text goes in as JSON), sleeping tabs and those that don't
  answer within two seconds by title and address. Choosing a result selects the tab with the same search open, and
  the list stays. `findtabschecks` runs on either engine.
- **Reading List** (`ReadingItem`, ikago://reading-list): pages saved to read later, in the session's optional
  `readingList` and shared between windows like bookmarks (`takeShared`); private windows have none. Opening one from
  the list marks it read. `repaired()` drops entries that aren't web pages or have impossible dates.
  `readinglistchecks`.
