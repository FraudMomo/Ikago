# Architecture: windows, state and the shell

## How it's built

- **State.** Each regular window has its own `BrowserState` (`Browser/State/`, split by topic into extensions): its
  tabs, groups, splits and recently closed. Spaces, settings, history and bookmarks are shared and copied between
  windows' states when one changes them (`readShared`/`shareChanges`). The first window's state
  (`BrowserWindows.primary`) owns the session file and saves the other windows in it. Private windows stay apart.
- **Session.** Saved atomically with a backup and encrypted (`SealedStorage`). Preferences live in
  `BrowserPreferences`; new fields are optional so old sessions restore. A removed option's field just goes (old
  sessions decode without it); one whose data must move somewhere else stays as a retired field, converted once at
  restore and cleared (`convertSidebarShortcuts`).
- **Window.** `BrowserWindowController` (`UI/Window/Controller/`, split by topic) owns the window, the content view
  controller and the commands. `BrowserRootView` (`UI/Shell/`) is the SwiftUI root: sidebar or rail, Top Tabs row,
  page card and overlays.
- **Hosts.** The sidebar, Top Tabs row and toolbar each run in their own `NSHostingView` (`IsolatedHost`), so their
  updates don't re-render the whole window. Anchors can't cross hosts: frames reach the shell through `ChromeModel`.
- **Pages.** `WebContentViewController` / `ContentHost` hold the page views in plain AppKit. Switching tabs moves page
  views between panes and a hidden parking view.
- **Window corners and margins.** The window is non-opaque with a clear background, and macOS clips everything in it to
  its own corner shape, so web apps and full screen put no margin around the page (`BrowserState.pageMargin`,
  `tabs-and-sidebar.md`). In the Sidebar layout the page is a card on the window's surface, `pageGap` (3 pt) from the
  edges, curved to `Radius.window` minus its margin; in Top Tabs it runs to the edges with square corners and the window's
  own corner rounds it. There is no API for that corner. `Radius.window` (16 pt) was measured on macOS 26 for this window style (full-size content view,
  unified toolbar): the driver's `windowfill:<png>` lays a color over the whole window, a `@2x.png` name saves it at
  2x, and the corner's edge (where the alpha reaches 0.5, row by row) was fitted with SwiftUI's continuous corner:
  best at 15.5 pt, 16 reads the same. Measure again when macOS changes it.
- **Overlays** (site card, prompts, password list, command bar, update card) live in the window's SwiftUI tree and
  show through `ChromeModel`. The command bar is in `coversTabs` while it floats, not while it is Ikago Home's search
  field (`paletteInHome`): a new Home tab keeps its hover and × in the sidebar. Every card, prompt, sheet and dropdown is one design (`UI/Design/ModalDesign.swift`): an
  `modalSurface` with one corner for everything that floats (`Radius.card`, 12 pt, below the window's 16),
  a deep shadow over a crisp contact line, no outline; Liquid Glass tinted with the card color at the Everywhere level (its own
  edge, no line of ours), opaque below it or with Reduce Transparency, where dark cards get a faint light edge from above
  (`softEdge`); modals dim the page (`ModalBackdrop`),
  content in `Palette.card` (ink chosen for the card, not the Space), `CardHeader` (an icon on a quiet tile, title,
  subtitle, Close), `CardActions` with `InkButtonStyle` buttons (ink for the primary, never the accent),
  `CardLinkButtonStyle` for a quiet leading action, `modalInset` for grouped rows and `modalInput` for fields, all
  without outlines. Prompts at the corner are `ModalMetrics.promptWidth` wide. Settings keeps its own controls, and its small window drawings (`SettingFigures`, `TabsMockup`, `LayoutCard`) are drawn like
  the window: the page a rounded card on the window's surface, and for Top Tabs running to the window's edges, with its address
  style (`FigureTabRow`, `FigureCard`, `TabRowStyle`'s shapes), so a change to the window's look changes them too. The agent chip and the update card are the
  top-right stack's first items; with the full sidebar docked they are footer cards in the sidebar's own host instead
  (`tabs-and-sidebar.md`). Full Sidebar Expand and Show Names use the browser window for active Liquid Glass.
  The page's AppKit tracking region stops at the sidebar's edge. Magnify uses a click-through child window (`RailOverlay`).
  AppKit sends pointer moves to every tracking area under the pointer whatever covers it, so the page's host
  (`ContentContainerView`) follows the pointer itself: wherever a click would reach something other than the page (a
  card, a modal's backdrop, Peek), the page's tracking region steps out from under the pointer and the page gets a real
  exit, on both engines. The page never moves for it, and clicks still reach it wherever it shows. An overlay in the
  window's SwiftUI tree needs nothing more; one that must let the pointer through returns nil from its hit test.
- **Toolbar controls** come from `state.chromeLayout` (`ChromeLayout`, `ChromeItem`): the person places them in Settings
  ▸ Customize, in twelve places (`ChromeZone`): the sidebar's top row (beside the traffic lights and at its end) and
  bottom row, the Top Tabs toolbar's left and right and the tab row's start and far end (one family; Tab Groups placed
  in any of them replaces the row's own hidden-groups button), inside the address field in every layout (`AddressFieldControls`),
  left and right of the address above the page, and the icon rail's top and foot. Settings ▸ Layout ▸ Buttons draws the window for the layout in use (`SidebarMockup`, `TabsMockup`: the Top Tabs one has the tab row with its two places, the rail down its left with both of its own, and the card with the toolbar's), with a list of unplaced controls per family. Placing an item takes it out of the
  other places in its family (`ChromeZone.family`). Never reuse a retired place's key for a new one. A new control gets a
  `ChromeItem` case. Places that were retired are read once into the nearest one (`ChromeLayout.Retired`). "Chrome" in
  names means Ikago's own UI. The address in the sidebar and the address in a bar (above the page, or Top Tabs) each
  keep a layout: moving the address swaps `chromeLayout` with `otherChromeLayout` (`switchChromeLayout`, from
  `browserPreferences`' didSet), the standard one for that place the first time (`ChromeLayout.addressInSidebar`,
  `.addressInBar`, also what new profiles start with). Restore sets both after the preferences, so it never swaps.
- **The Menu control** (`ChromeItem.menu`, `BrowserMenuButton`) pops a real `NSMenu`, not SwiftUI's `Menu`: its items
  run the window controller's own selectors with the main menu's shortcuts (read from it, so rebound keys show), and the
  zoom row is a hosted view that keeps the menu open. macOS 27 hides menu item images unless an item sets
  `preferredImageVisibility = .visible`.
- **On Startup** (Settings ▸ On Startup, `StartupBehavior`): the session always restores; a launch that isn't opening
  links then applies the choice (`BrowserState.applyStartup`): nothing, a new tab, a fresh start (a new tab, every
  tab but the pinned ones closed as a close does, so Recently Closed has them), or the listed pages, each reusing a tab
  already at that address. Unset is where you left off, so old profiles keep it.
- **Performance Stats** (View menu) is one small card in the window's bottom-right corner (`PerformanceOverlay`): a
  layer-backed view with no blur and no SwiftUI, updated once a second, so showing it costs next to nothing. Don't put
  live measuring (hit-test grids, full-window drawing) behind it: that is what made it slow the app it measures.
- **Shortcuts.** `MainMenu` holds every shortcut. `ShortcutRouter` sends ⌘/⌃ keys to the menu before the page (⌘C, V,
  X, A and Z stay with the page). Shortcuts are user-changeable (`KeyBindings`).
  The Bookmarks menu skips its dynamic rows when AppKit asks for shortcut keys without images. For a full menu
  update, each submenu uses its folder ID to load its own children.
- **Liquid Glass level** (`GlassLevel`, `BrowserPreferences.glassLevel`, shared by every window; Settings ▸ Appearance,
  `GlassLevelSlider`): Off, Tabs (the sidebar's tabs alone: pinned tiles, the grid, the selection: `Palette.glassTabs`;
  tab views draw with `Palette.forTabs`, so `glass` and `glassControl` answer for tabs the same at every level),
  Controls (adds buttons, fields, small capsules: `Palette.glass`), Sidebar (adds the window's surface,
  the sidebar, rail and tab row: `BrowserState.glassSurface`) and Everywhere (adds cards, prompts and dropdowns:
  `Palette.glassCards`, read by `modalSurface`). A new glass surface asks the palette which level it belongs to, never
  the preference. Unset is Everywhere. The older switch (`UISettings.glass`, still written as "not Off") and
  `glassWindow` are read once into the level: glass on controls and overlays with a solid window became Controls.
  The order is `allCases` and the slider's `step`; raw values are what is saved, so Tabs, added later, is 4 and the
  others kept theirs. `glasslevelchecks` covers the mapping, what each level reaches and the slider's detents.
- **Settings** are `ikago://settings` pages: categories, sub-pages (`SettingsSubpage`) and sections (`PageSection`).
  A new section must be listed in its sub-page, and every setting goes into `SettingsSearch`'s index. A setting that
  does nothing in the current layout isn't shown.
- **Full screen** is macOS's own, untouched: a Space of its own, the frame (below the camera housing), the menu bar
  and Dock, and the standard titlebar that slides down with the menu bar carrying the system's traffic lights (the
  window's empty toolbar, which only centres the windowed lights, is hidden meanwhile). Ikago only sets
  `state.isFullScreen` in the window delegate's will-enter and will-exit (`BrowserWindowController+FullScreen`):
  layouts then reserve no room for the lights (the sidebar's top row, the rail, the Top Tabs row) and the page meets
  the screen's edges. The layout stays the person's own; nothing hides or peeks. The system's lights wait out the exit
  animation unseen (`TrafficLightsMotion.waitsForFullScreenExit`) and fade in at did-exit, when the toolbar is back:
  during the animation their titlebar is the short standard one, so they stood too high and jumped down at the end.
  The toolbar can't come back sooner: AppKit resets its visibility just after will-exit.
- **New windows in full screen:** while an Ikago window is full screen, macOS takes every new titled window full
  screen into a Space of its own. Chromium's hidden windows opt out on their first update
  (`ChromiumWindowGuard.keepOutOfFullScreen`), or each became an empty black full-screen Space. A new window of Ikago's
  own that must not join full screen sets `.fullScreenNone` or `.fullScreenAuxiliary` before it is shown.
- **Several windows.** Tabs move between windows with their live page (`release`/`adopt`), never reloaded.

## Traps

- **Moving the traffic lights.** `positionTrafficLights` moves the system's buttons, and AppKit works out the titlebar's
  pointer areas from where they were, redoing them only when the window is activated again. Until then nothing in the
  titlebar's strip (the sidebar's top row, the Top Tabs row) lit up under the pointer, so it refreshes them after a move.
  The driver's `eventlog` and `hitat` show what the pointer reaches; hover needs a real pointer to check.
- **Keys a page didn't mark handled** (its script reacted without `preventDefault`, and the key had nothing to do by
  default) come back from the engine through `NSApp.sendEvent`, climb the responder chain and end at the window, where
  AppKit beeps. `BrowserWindow.noResponder(for:)` ends a page's key there silently; fields and controls keep the beep.
  The re-sent key goes to the key window, which a check's background window isn't: test the window's decision
  (`pagekeychecks`, `CEFPageKeyChecks`), not a key's sound.
- AppKit views in SwiftUI that fill their space conform to `FillingViewRepresentable`. A plain `NSViewRepresentable`
  makes SwiftUI solve Auto Layout on every layout, which is slow.
- A host's `updateNSView` sets `rootView` inside `withTransaction(context.transaction)`, or animations stop at the host
  boundary.
- An `NSHostingView` near the title bar needs `safeAreaRegions = []`, or it draws below its frame and clicks fall
  through.
- Don't switch between large subtrees with an `if` at the root of a view: it rebuilds the window and once overflowed
  the stack.
- Glass can't render offscreen, so drag images use plain fills. Never call `glassEffect` directly; use `.surface`
  (`.glassControl`, `ModalSurface` and `TabSelectionHighlight` are the other places that call it).
- **`CardShadow` casts from a shape half a point inside the outline and cuts at the outline.** Cutting a point past the
  outline (an older fix for a dark antialiased line round light cards) left a ring of the page, unshadowed, round every
  see-through card: a white outline on dark glass cards over a light page.
- Lay out for full screen from `state.isFullScreen` (set as the transition starts), not the window's style mask.
- Quitting answers `.terminateLater` and flushes cookies first. Terminate from the run loop, never from inside a
  main-actor `Task`, which blocks.
- Closing the first window while others are open hands it another window's tabs (`handOver`), so the session keeps
  its owner.
- A new drag type reaches drop targets only once Launch Services knows the app: a debug binary run directly needs
  `lsregister -f build/debug/Ikago.app`.
