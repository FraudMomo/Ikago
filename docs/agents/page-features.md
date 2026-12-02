# Page features

A map of the features around the page. Each one works on both engines unless it says otherwise.

## How it's built

- **Address bar and command bar.** `CommandPaletteModel` drives every address style. `OmniboxEngine` ranks
  suggestions on Chromium's relevance scale. The field is AppKit (`AddressTextField`). Commands and settings are
  results too (`PaletteActionCatalog`). Remote suggestions are opt-in and use cookie-free sessions.
- **Peek** (`LivePeekPanel`): a link in a floating card over the window. Keeping it moves the same live page into a
  tab without reloading. `LinkPeek` decides which clicks peek.
- **Find** (`FindBarModel`): per tab. Chromium counts matches itself; on WebKit `FindHighlights` counts and marks them.
- **Reader** (`ReaderScript`, `ReaderOverlay`): rebuilds the article from an allow-list of tags into a web view that runs
  no scripts.
- **Translation:** Apple's Translation framework, on device. It runs only from a view, so `TranslationHost` owns the
  task.
- **Save Page** (`SavePageSheet`, `WebTab.exportPage`): document, PDF or image, from each engine's own export.
- **Notifications:** a page-world shim stands in for `Notification`; the site's saved permission decides, and
  `UNUserNotificationCenter` delivers.
- **Web apps** (`WebApp`, `WebAppLauncher`): a launcher in ~/Applications that opens a sidebar-less Ikago window.
- **Downloads.** `DownloadCenter` owns progress and cancellation; `DownloadHistoryStore` saves history with a backup.
- **Media island** (`SidebarMediaPlayer`): the playing tab's controls in the sidebar.
- **Memory.** `TabMemoryManagement` unloads background tabs after a time (Conservative, Balanced or Responsive), never
  by RAM quota.
- **Performance tools:** View ▸ Performance Stats (`PerformanceOverlay`) and `ikago://performance`.
- **Notes** (`ikago://notes`) and **page assistance** (`PageAssistantView`, Apple Foundation Models, off by default).
- **Home** (`ikago://home`, `HomePage`): the new-tab page.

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
- **Save Page on WebKit:** a print operation hangs without its sheet, so paged PDF is built from `createPDF` slices.
- **Clearing download history never deletes files.**
- **Delayed previews and Peek never wake unloaded tabs.**
- **Page assistance** reads the page only on an explicit request. Page content is untrusted data, and it has no
  browser tools.
