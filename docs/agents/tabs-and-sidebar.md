# Tabs, sidebar, groups and split view

## How it's built

- **Model.** `TabItem`s live in `BrowserState.tabs` (every Space). `pinnedTabs`, `regularTabs` and `sidebarOrder` are
  the active Space's. Groups are `TabFolder`s: they nest (`parentID`), can sit among loose tabs (`afterTabID`), be
  hidden (`isClosed`; `reopenFolder` shows one again collapsed, but open when it selects one of its tabs: a shut group
  with its active tab beside it reads as a one-tab group). In the Sidebar layout everything above the New Tab line is pinned: a group there keeps its tabs,
  unloaded, when they close (`isInPinnedFolder`), as a pinned tab does; closing one that is already unloaded and not in
  front removes it for real, into `closed`, so ⌘⇧T restores it with its pin. Lists of groups read `listedFolders`; tab order for ⌃Tab is
  `orderedSidebarTabs` (the pin grid, then the sidebar's rows). Moves go through the model (`move`,
  `moveSidebarRows`, `placeFolder`), never by editing arrays in views.
- **Attention (unread badges).** `TabItem.attention` is a `TabAttention`: none, a dot, or a count. It is runtime state,
  never saved (except a live folder item's unread dot, below), and has two sources. The page's title (`TabAttention(title:)`, read in `BrowserState.updateTitle`) gives
  a count from a leading "(3)" or "[3]", from "Inbox (12) - …" in a short table of mailbox words (so "Dune (2021) - …"
  isn't mail), or a dot from a leading "* ", "! ", "• ". Only the first 160 characters are read and counts are capped
  at 999, drawn "99+" past 99. A shown page's notification (`WebNotifications.deliver`, both engines) sets
  `hasNotification` on a tab that isn't active: a dot only when the title gives nothing. The dot clears when the tab
  becomes active (`activeTabID`'s `didSet`, so every way of selecting counts), or when a title count drops to zero.
  Hibernating clears all of it (a stale title would lie). Views ask `attention.visible(whileActive:)`: counts always
  show, a dot never on the tab being looked at. `AttentionBadge` (UI/Design) is the capsule or dot; rows draw it at
  their trailing edge (`TabRowView`, Top Tabs' `AttachedTabLabel`), icon tiles at the favicon's corner
  (`attentionCorner`: pinned grid, rail, pinned Top Tabs). Later features should read
  `attention`, not the title (live folders' unread items are a third source). `attentionchecks` covers parsing and each layout.
- **Watched pages.** `TabItem.watch` (`WatchInterval`, saved as optional seconds in `SavedTab.watch`; an unknown value is
  ignored) makes a tab reload in the background. `TabWatcher` (owned by `WebContentViewController`, synced in `reconcile`)
  runs one sleeping loop per watched tab; each tick calls `TabController.checkWatchedPage`, which mutes and
  `reloadIgnoringCache`s the page, unless the tab is on screen, loading, playing sound or holding the camera or
  microphone. Every finished load of a watched tab calls `readWatchedPage`: after a one-second settle it reads
  `document.body.innerText` through `WebTab.callAsync` (isolated world, both engines, capped), collapses whitespace and
  hashes it (`PageWatch.digest`). `TabItem.noteWatchedText` compares with the last digest (runtime only, so the first
  read after launch is the baseline): a difference on a tab that isn't shown sets `hasChanged`, a dot in `attention`.
  `markSeen` (selecting the tab) clears it; it survives hibernation. A failed load keeps the last good digest. Sleep:
  a watched tab is exempt from memory-pressure and idle sleep (`TabMemoryManagement.eligible`); one with no page (just
  restored, or put to sleep by hand) is started by its next check and then stays awake. No watching in private windows
  (`BrowserState.watch`, `TabWatcher.sync`). `watchchecks` (debug-only 3 s interval) covers it.
- **Live folders** (`Browser/LiveFolders/`, `BrowserState+LiveFolders`). A `TabFolder` with `live` (a `LiveSource`: kind
  feed or one of three GitHub searches, the target, and `seen`, the ids ever brought in, newest first, at most 400) fills
  itself with one tab per entry: unloaded (`isHibernating`), newest first, at most 25, marked by `TabItem.liveItem`
  (`LiveItemMark`: the entry's id, `unread`, `kept`; saved as `SavedTab.live`). All are optional, so older sessions restore as
  plain folders. `mergeLiveItems` is the one place that changes the items: an id not on a tab and not in `seen` is added
  unread; an unopened item the source dropped is removed; an opened one (`kept`, set by `TabItem.markOpened` when
  `activeTabID` takes it) stays, as does the active tab; the items are put in the source's order in the slots they already
  hold in `tabs`. Leaving the folder clears the mark (`TabItem.folderID`'s `didSet`), so a tab taken out is ordinary and,
  being in `seen`, is not brought back; closing an item in a non-pinned folder removes it the same way. The unread dot is
  `TabAttention.dot` through `attention` (so every layout draws it, and it is the one attention that is saved: a dot
  survives a relaunch); `showsSleeping` keeps unopened items from being drawn dimmed with a moon. Refreshing is
  `refreshLiveFolder` (one in flight per folder, a second caller waits for it): on a timer every 15 minutes
  (`LiveFolderRuntime.interval`, started when a window has a live folder, ending with the window), on expanding
  (`toggleFolder`, at most once a minute), and from Refresh Now. A failure only sets `LiveFolderRuntime.errors`: the header
  shows a warning with the reason as its tooltip and the items stay. A site's address is resolved to its feed's address once
  and kept as the target. `LiveFolderMarks` draws the warning and the unread count in the header, and at the tile's
  corner in the icon sidebar; the Top Tabs chip shows neither (its tabs carry their dots). New Live Folder… is in the Tab Groups menu,
  the Tab menu and the command bar; the folder's menu has Refresh Now, Edit Source… and Convert to Regular Folder. Not
  offered in private windows. `livefolderchecks` covers it; the readers are in `parserfuzzchecks`.
- **Sidebar rows.** `SidebarOutline` (`state.sidebarOutline`) is every row the sidebar can list, as a tree: the pinned
  rows above the essentials (`TabItem.pinAboveGrid`), the essentials' own row (`.essentials`: the grid, never moved), the block (pinned rows, and groups with the pins placed after them), the divider (the New Tab
  line), then loose tabs with groups among them. A group's rows are its groups, then its tabs; split tabs are one row.
  Views leave rows out (the divider when New Tab is off, loose tabs under Top Tabs, the rail's pins and essentials),
  never the model. ⌃Tab order is its tab order.
  Deep groups stay in the outline and tab order. Only the drawn indentation is capped to keep labels usable.
- **One drop rule.** A drop's target is `.before(row)`, `.into(group)`, `.end`, `.essential(before: tile)`. `acceptsSidebarRows` says whether it goes anywhere and `moveSidebarRows` moves it: into the
  essentials a single tab becomes one, before the tile named. For rows of the list,
  `SidebarOutline.place(for:at:)` gives the place, or nil (a group into itself, or above the essentials). Into an open
  group is first, into a shut one last; inside a group a row lands among its own kind. `moving(_:to:)` is the outline
  with the rows there, and `BrowserState.apply(_:)` writes an outline back: above the essentials tabs are pins above
  them, above the divider pinned rows, below it loose tabs, in a group members; groups get their parent and `afterTabID`
  from their place. `outlinechecks` tests each case and thousands of seeded moves read back.
- **Sidebar list.** `SidebarOutlineList` shows the rows in AppKit's `NSOutlineView`, one list for the whole sidebar, and
  reordering is the outline's own drag and drop. The view only turns the pointer into a target and shows the place the
  model gives: over a row's upper half, before it; over a group header's lower half, into it; over a tab's lower half or
  in a gap, before the row below. Over the essentials' row, `SidebarEssentials.spot` says what is under the pointer: its
  band (the top 16 pt) is before it, a tile is the essentials before that tile. The list
  takes every drop on that row: views inside a row never see drops. So the row's height and the grid's columns come from
  the state (`SidebarEssentials.height`), and the grid never scrolls by itself. Scrolled past, the row floats at the top: it is AppKit's floating group row (`isGroupItem`), the rows passing
  under it are masked (`maskUnderEssentials`), drags over it aim at it (`floatingEssentials`), and since AppKit hosts it
  outside the outline, the list's scroll view takes drops there and hands them to the outline (`OutlineScrollView`). The list spans the sidebar's margins with its rows inset inside them (`insets(for:)`), never content insets: AppKit placed the floating row partway along those while a drag moved the gap. It asks on every drag move
  (`SidebarOutlineTable.draggingUpdated`) and sets the place every time; the drop lands where its gap showed
  (`shownDrop`), and the gap closes before the rows move. Rows are SwiftUI views in reusable cells
  (`OutlineHostingCell`, in `SidebarOutlineRows`); a row's place (indent, card piece) is the cell's insets and the row
  view, set again after every change, never baked into its content. The icon rail uses the same list with tiles as cells
  (`OutlineRailCells`).
- **Selection.** The active row's highlight fades from the old tab to the new one (`TabSelectionHighlight`) in the
  sidebar and rail (a quiet piece of Liquid Glass with glass on; a flat fill otherwise and in lifted drag images) and tab row: rows live in separate hosts, so it can't slide between them. The page switches at once
  (`WebTabContainerView.show`). The list's rows hold the palette they were made with, so anything they draw from it
  that can change (dark mode, glass) belongs in `OutlineStyle`, whose change makes them again: without `glass` there,
  turning glass off left the selection as glass.
- **Fixed design.** Most of the look is fixed, not a setting: the sidebar is on the left, no gap between sidebar and
  page (`sidebarGap`), the Top Tabs bar 34 pt (`tabsToolbarHeight`), the
  address style (Address Field or Site and Title). Groups have a style (`GroupLabelStyle`, Settings ▸ Tab Groups): Folders
  (`minimal`, a small marker in an indented folder list), Card (`card`: the header and its tabs on one soft card of the
  group's color, the header a plain row in the ink, `OutlineStyle.plainCards` a slightly stronger tint) or Color pill
  (`groupsAsPills`: a tinted pill heading a tinted card). `groupsAsCards` is either card style. With pills, Color edge (`groupsShowColorEdge`, saved as
  `BrowserPreferences.groupColorEdge`, nil = shown): the 3 pt bar of the group's color along the pill's leading edge.
  The Agents group draws no edge. No tab counts. Essentials have three or four columns. A setting that is removed keeps
  its saved field ignored, or reads an old value as the nearest one (`TabsAddressStyle`, `GroupPlacement` decode an
  unknown value as the default).
- **The window's surface and the page card.** The docked sidebar (Full or Icons) draws no card: it is content on the
  window's own surface and reaches the window's top, bottom and left edges (`BrowserState.sidebarRowTop` is its top
  row, 8 pt, also the lights' line). The surface is the window's color, its frost with the translucent sidebar, or with
  Liquid Glass (`windowIsGlass`) one full-window glass layer behind the shell that runs past the window's edges (no rim
  shows). Below the Sidebar level of Liquid Glass (`GlassLevel`, `architecture.md`) the surface stays the window's color
  (`BrowserState.glassSurface`), and the sidebar that slides in over the page is that color too (`sidebarPanel(solid:)`). The page is the only card. In the Sidebar layout it is `pageMargin` (`BrowserState.pageGap`, 3 pt) from the top,
  right and bottom edges, and from the left one while the sidebar or rail is hidden, with `pageCornerRadius` =
  `Radius.window` - margin (13 pt), concentric with the window's corner. A bar above the page (`showsPageAddressBar`) is
  the top of that card: the page's own opaque theme color when it has one and Settings ▸ Layout ▸ Address Bar ▸ Match
  the page's color is on (`BrowserPreferences.pageColoredBar`, unset on; `pageThemeColor`, from both engines'
  `didChangeThemeColor`; the bar's ink is `pageBarPalette`, `Palette(_:over:)`), else the card's color, or with the
  frosted window see-through (`BrowserState.pageBarColor`), so it reads as a lighter sheet of the frost that settles
  into the solid page. Top Tabs, web app windows and full screen have
  no margin and square corners: the rows and page run to the window's edges and the window's own corner rounds them
  (macOS clips a window's content to its shape; Chromium's pages too, verified with a red page, `windowfill` and
  `windowshot`). Never give the page its own corner radius at the window's edge: two anti-aliased curves that nearly
  agree leave a hairline of the surface in the corner. In Top Tabs the tab row sits on the surface above the card (glass
  too, `windowIsGlass`), and the card below it holds the address bar, the bookmarks bar and the page (`topTabsCard`); both
  top corners of the card round under the tab row (`topTabsCardCorner`, `PageCardCornerEdge`) unless in full screen, and
  with the rail docked the page's left edge is square against it. The sidebar that slides in over a hidden one is the only
  floating card, in `cardMargin` (6 pt) with its shadow (`sidebarPanel`). Everything that sits near the edges (assistant,
  traffic lights, peek, the held clip in `ContentContainerView`, split panes through `WebTabContainerView.cornerRadius`)
  reads these values, never a literal. `UISettings.inset` is still written for older builds and read by nothing.
  literal. `UISettings.inset` is still written for older builds and read by nothing.
- **Sidebar modes** (`sidebarMode`): Full, Icons (`SidebarRail`), Hidden (slides in at the window's edge) or Off. Top
  Tabs has no Full. The edge strip (`SidebarPeek`) peeks it through `RailPointerTracker`; leaving the strip starts
  `endPeek`, which waits while the sidebar is hovered or in use, so a reveal the pointer never reached still goes.
  `RailTrackingView` catches up with a pointer resting where a view arrives or changes, but never opens from it: a
  resize or move of the window, the window or app coming forward, or the view arriving all hold it (`stillAt`) until
  the pointer moves. Its `contains` must use `bounds`, not `visibleRect` alone, which for the 10 pt strip counted the
  whole window (every resize then "found" the pointer on the edge). `edgepeekchecks` resizes the window in steps with
  `RailTrackingView.pretendScreenPointer`.
- **The page while the chrome around it animates** (sidebar Full/Icons/Hidden, the page assistant, the address bar
  moving above the page): `ContentHost` resizes the page once, never per frame (a Chromium page's layers drift: after
  each animated move of the address bar its content layer was taller than its view by a growing amount and the page's
  top was cut; WebKit's page process spent 37–50% CPU). `BrowserRootView.pageSideChrome` and `pageVerticalChrome` are the
  width and height of everything around the page, from the final layout, and must match the real layout exactly (a bar
  that comes or goes above the page changes `pageVerticalChrome`): the host knows where it is going from the change of
  those numbers. A `.transaction(value:)`
  on the host starts the hold with the transaction that animates the change and asks SwiftUI when that animation is
  removed. During the hold the page keeps its place at the host's leading and top edges (it moves with the sidebar's
  edge, and the assistant covers its trailing part) and the host clips it to the card's rounded shape. A page that
  will grow takes its final size at once; one that will shrink keeps its size and takes the final one in the first
  layout after the animation's end, at whatever size that brings (the window may have been resized meanwhile, and the
  destination never reached: the page then stayed held, Settings cut off). Don't release the hold at the completion
  itself: SwiftUI reports it one layout before the host's last width, and the page would be resized twice. `sidebartimeline`, `sidebarshots`
  and `sidebarrapid` (driver) show the motion; `sidebarmotionchecks` (also: no Chromium layer taller than its page after many address bar moves) and
  `animationprobe:sidebar-states` verify it; `addressprobe:<n>` prints the page's views and layers after each move.
- **Sidebar slide and the traffic lights.** The docked sidebar (`sidebarDock`) is in the tree only while docked, and
  comes and goes with `.move(edge: .leading)` on `SidebarSlide.animation`, a spring that lasts as long as the lights'
  (`SidebarSlide.duration`). The panel keeps its width and travels as one piece while the page follows its edge. The
  rail/full choice is `sidebarIsRail` (not `showsSidebarRail`, which also needs the sidebar visible): reading the latter
  made a leaving dock take the other form's width, and its own `.animation(value:)` replaced the slide's curve. Never
  mount the dock for a while after it leaves; the transition keeps it. The lights follow in `positionTrafficLights(glide:)`
  (`applyChrome` only): `TrafficLightsMotion` puts them at their final place at once and adds a `CASpringAnimation`
  (the same critically damped spring as SwiftUI's `spring(duration:bounce: 0)`) with `isAdditive` on the layer's
  translation, plus a fade, so they travel with the panel in step (measured within a few points through the whole
  motion: `sidebartimeline` prints `sidebarlights`). It works on the system's buttons and on Ikago's own host
  (`RailWindowControls`, the rail's column); a leaving rail's own lights stay until the glide ends. Changing form (rail ↔ full sidebar) glides
  Ikago's own lights between the rail's column and the full sidebar's row on `SidebarSlide.animation` (`TrafficLightsMotion.form`,
  `placeRail(fromRow:)`, `glideToRow`), and the system's take over in the row when it ends; a new host is laid out once
  in the row first, or it draws its end at once. It restarts from where
  the lights are drawn, so a quick toggle never jumps. A peeking sidebar's lights use the same glide on the peek's own
  spring. Top Tabs and web app windows don't glide; in full screen the lights are macOS's, in its titlebar, and the
  first placement after it is shown as is (`TrafficLightsMotion.reset`). Reduce Motion: no slide, a short cross-fade of the panel and the lights, and the page takes its
  place at once. Icons ↔ Full swaps the lights between Ikago's and the system's without a glide.
  AppKit ignores `miniaturize` and `performClose` while the window's own button is hidden or clear, as it is on the
  rail: the drawn Minimize and Close show it for the call (`minimizeBehindDrawnLights`, `closeBehindDrawnLights`). The drawn lights take a window's first click,
  like the system's. One hover region spans the whole control group, including the gaps between buttons.
- **The hover sidebar backdrop** (`RailExpandBackdrop`) uses the docked sidebar's frost when translucent, Liquid
  Glass over the Space's color when glass covers the window, or the Space's color alone. Full Sidebar Expand and Show
  Names live in the browser's own SwiftUI tree so macOS draws their native glass as active when the window is key.
  The page's AppKit host moves the leading edge of its tracking region to the sidebar's trailing edge without
  moving or resizing the page. AppKit's traffic lights sit above the shell and keep receiving input.
  The debug driver's `windowstack`, `railhoverat`, `railcloseprobe` and `railwatch` compose the browser's own window
  and children. `railhoverchecks` checks the viewport edges and hit-tests the covered and exposed page before,
  during and after the sidebar is open.
- **Show Names** (`RailHoverEffect.widen`) opens a wide `SidebarRail` over the page. The icon, name and selection
  share one tile in the outline or essentials column. Section changes, scrolling and drags use the rail's layout.
  When the section handle toggles pins and groups, the pin strip clips to its animated height and the outline
  applies the restored rows together. Animating each child as its parent reappeared made labels cross.
  The divider spans the named rows. Spaces and toolbar controls open into labeled buttons. With Liquid Glass on,
  pinned tiles and the footer have their own native glass. Named rows reuse the full sidebar’s tabs, group headers
  and New Tab label while keeping icons in the rail column. Show Names stores an Expand fallback for older releases
  using the same profile. Its sidebar holds and closes like Full Sidebar, and the traffic lights stay in place.
  Opening, the panel and its copy fade in over the rail's own tiles, which step aside only once it is all the way out
  (`RailHoverModel.revealed`, `RailHover.revealLength` after `open`): swapped as it started, the tiles popped into rows.
  Closing, `RailHoverModel.covered` turns false as `closing` starts, so the rail's own tiles are back under the panel,
  which narrows and fades onto them (`RailHover.handover`, eased out over the whole close). Kept covered until idle,
  the named rows swapped for the tiles in one frame at the end (a pop); faded on `conceal`'s slow start, the whole
  handover fell into the last few frames. Magnify's islands are chosen while arming, at no strength, so `open` fades
  them in: chosen in the update that opens, they were drawn whole in one frame. `transitionchecks` records each
  effect opening and closing and fails a step that carries most of the change or stands far above its neighbours.
  The tab hover card shows on the wide panels' tiles (the copy's tiles have `tabHoverCards`; under Magnify its islands
  name the tile instead), and an effects window that lets the pointer through never blocks it (`tabHoverBlocked`
  ignores this window's child windows that ignore the mouse or are invisible).
- **Magnify reaches the list's tiles** through `SidebarOutlineController.railHover`, a property of its own: SwiftUI didn't
  update the list for an environment change alone, and an environment kept and read back later (a row made when a group
  opens) came back without it. Under Magnify the rail's own buttons (the sidebar button, the controls, the Spaces) grow a
  little and take a hover fill in place (`RailButtonGrow`), and their name shows on an island just past the rail
  (`RailButtonLabel`, from `RailHoverModel.buttonLabel`): the overlay lets the pointer through over them, so its copy
  can't draw them, and the overlay window shows for the label alone too (`syncOverlay`). Which button is hovered is
  `RailHoverModel.hoveredButton`, read from the polled pointer with everything else: a button's own SwiftUI hover
  missed its exit when the overlay covered it or the app went to the background, and stayed grown.
  The effect closing onto a button keeps the pointer read (`RailHoverModel.phase` going idle stops the timer only off
  the buttons), or the button's hover went with the timer and came back only when the pointer moved.
- **A rail row's coordinate space** (`RailSpace`, kept per outline node in `SidebarOutlineList.railSpaces`) belongs to
  the row's cell in the window. A rebuilt list (a layout or setting change) hands the space to a new cell while the old
  one, out of the window, can still update: `RailSpaceAnchor` takes the space only for a view in a window, or Magnify
  measured rows against a detached view and skipped their tiles until the sidebar was expanded and folded again.
- **Magnify's look.** A small peak (`RailHover.largest` 1.15, one neighbour either side at 1.05, `Animation.ikago`), stepping
  from tile to tile. In a gap on the rail (the line above New Tab, between sections) it stays on its tile: letting go
  there made the islands vanish in one frame and the effect close and open again as the pointer crossed it. Farther
  than `tileReach` (32 pt) from every tile, on the rail's empty places (by the lights, below the last tile), it lets go
  as off the rail: it stayed open until the pointer left the rail. A closed tab's tile, still animating out, is passed
  over (`RailHoverModel.itemExists`), so the carousel goes to the tile taking its place. A continuous Dock-like lens (every item grown by its distance from the pointer, islands scaled with
  it) was tried and dropped: at a Dock's sizes the islands overlap on a 40 pt pitch.
  Icons are laid out at their grown size (`RailMagnifyIcon` hands its content the size), never `scaleEffect`ed: a
  scaled bitmap is blurry. Each item sits on an island (`RailRowContent`): Liquid Glass while glass is on (faded with
  the growth), else `FrostedBacking` (UI/Design/SidebarMaterial) in proportion to the growth (`RailHover.frost`), no
  outline (not `CardShadow`, whose cut leaves a bright line round a see-through card: `IslandShadow` cuts exactly at the
  outline), never shorter than its 36 pt tile (`islandHeight`; shorter, the tile's top and bottom showed), with the name
  at `nameSize` and one font weight (a weight that flips between names flickered). The rail's own icons stay hidden
  for as long as the overlay covers them and come back at once (never inside the tile's fade) in the update that takes
  the copy away. The overlay window goes a turn later, and only after the browser window has drawn and committed
  that update (`RailOverlay.show`: `displayIfNeeded`, `CATransaction.flush`): the window's alpha reaches the window
  server at once, the views' changes only when the transaction commits. Faded back in under the shrinking copy both
  drew (brighter); hidden before the rail had drawn there was a frame with neither (a blink). The rail's own tile chrome (glass, highlight) fades
  under an island (`railTileChrome`), or its rim shows through the frost. Magnify's tab tiles take no hover fill of
  their own (`quietHover`). Magnify ignores `holdsChrome` (an address being typed, Downloads open): it kept the
  islands open; only Expand's sidebar holds still for it. `SidebarHover` always clears on exit; only entering waits
  for the list to be still.
- **Rail hover effects** use one state machine (`RailHoverModel.phase`). Full Sidebar expands from anywhere on the rail
  and its sidebar slides in whole. Magnify uses a click-through child window (`RailOverlay`): the window server sends it
  pointer moves where its islands draw, and the rail's own buttons keep their clicks. The window stays attached (alpha
  0) once Magnify has used it, so it takes the pointer only while Magnify is the effect: the controller's
  `onPassThrough` lets everything through for Show Names and Full Sidebar, or the invisible window swallowed every click
  meant for their sidebar after a switch from Magnify (`railhoverchecks` checks it). Magnify draws a copy of the rail
  while the rail's own icons step aside. Only the real rail's icons register with the model; the copy's icons grow by
  the real rail's keys (`RailMagnify`). Look at the graph in the model's doc comment before changing it.
- **Top Tabs** (`SidebarTopTabs`, `TabsToolbar`): the Space's tabs above the page card, groups as chips, an optional rail
  of pins and groups. The strip of tabs is the window's surface and the sheet (the active tab and the toolbar,
  `Palette.tabSheet`) is lighter than it: white over a light Space color, a dark Space color lifted toward
  white (more with glass, whose own surface is lighter). Light or dark goes by the Space's color, not the mode
  (`Palette.surfaceIsDark`): a Space may be white in dark mode or black in light. The chrome on that color follows it
  too: its ink, the frost's appearance (`WindowBackgroundView`), and the color scheme of the sidebar, rail, tab strip,
  toolbar and the window's glass, so their glass and controls match. Pages and cards still follow the mode. With
  page-colored bars on (`BrowserPreferences.pageColoredBar`), the active tab, address bar and bookmarks bar together take
  the active page's `themeColor` (`topTabsSheetColor`, ink from `pageBarPalette`), and each split pane's bar (`PaneBar`)
  takes its own page's color in Top Tabs as well as in the Sidebar layout. The card has one hairline
  (`Palette.ring`, 0.5 pt, quiet: the sheet already differs from the strip, and quieter still with glass), along its top edge, drawn by the tab row
  (`PageCardTopEdge`, meeting `PageCardCornerEdge` at both rounded top corners when not in full screen) so the active tab can open it; it has no other line. Both address
  styles draw the row the same (`TabRowStyle`): the active tab is `AttachedTabShape` in the card's color
  (`topTabsSheetColor`), its bottom edge the card's top edge: its concave flares land exactly
  on it, its fill covers the top-edge hairline under the tab, and its outline (`AttachedTabOutline`, half a stroke
  inside) carries the hairline up the arch and down, so tab and card are one shape with no line across the tab's base.
  Inactive tabs are pills on the surface with a hover fill, no dividers. The + after the tabs is a glass circle (`glassControl`) with glass on. A group's colored outline replaces the arch's
  hairline on its active tab, and the line under its tabs and chip is as before. The styles differ only in the address
  bar, which is the card's own color (`BrowserState.cardBarColor`; split view `PaneBar`s take each pane's own `themeColor(of:)`): Address Field
  has a filled field with the whole address, and Site and Title has the page's title and site as words on the
  bar, and a soft fill on hover.
  In split view `pageTopIsSquare` is false: each pane has its own bar (`PaneBar`). Top Tabs' page meets the window's
  edges with no radius, so its panes take `paneCornerRadius` (`Radius.card`) and round their tops, keeping the bottoms
  along the window's edge square (`paneBottomIsSquare`, `TabHostView.touchesBottom`). The Sidebar layout's address bar
  above the page gives way to the same pane bars in split view (`showsPageBarAbove`), and its panes round all four
  corners in the card's margins. Check page corners in a `windowshot`: `viewshot` draws flipped layers' masked corners
  mirrored. `LayoutSwitch.set` changes layouts in one frame with a cross-fade.
- **Groups in the tab row.** `TopRowEntry.row` orders the row from `TabRowGroupOrder` (`BrowserPreferences.tabRowGroups`,
  unset = Anywhere): Anywhere keeps each group where it is saved (the block's groups first, the others after the loose
  tab they follow, `TabFolder.afterTabID`); Start and End gather every group, chip and tabs as one piece, before or
  after the ungrouped tabs, in their saved order among themselves. Dragging a chip puts it before or after another chip,
  or (Anywhere only: `groupsMoveAmongTabs`) before or after a loose tab; on a tab of another group it goes before that
  group at the group's first tab and after it at the last (`TabDropTarget`, through `rootFolder(of:)` and `placeFolder`),
  and on the row's empty end (`stripDrop`) it goes last (`placeFolderAtEnd`). The order is only a display rule: the model
  is the same in every mode, so changing it back loses nothing.
- **Drags** carry `TabDrag` (`app.ikago.tab`) or `GroupDrag` (`app.ikago.group`) on the pasteboard, so the same drag
  works across the sidebar, rail, Top Tabs, Space dots, split targets and other windows. Selected tabs travel with the
  dragged one (`TabDrag.companions`).
- **Split view** is `splits: [[String]]` (groups of 2 to 4 tabs). Helpers are in `BrowserState+Layout`;
  `WebTabContainerView` arranges panes in nested `NSSplitView`s; drops onto the page use an AppKit `SplitDropTarget`.
- **Window dragging.** A `WindowDragArea` sits behind the sidebar, tab row and page card, so empty chrome moves the
  window. With the address in the sidebar the page's top does too: a thin line (`PageWindowGrab.band`, 15 pt)
  measured from the window's top edge, so the page's own part is the band less the margin
  above it (`PageWindowGrab.edge`), after a brief press and hold, and a double-click there zooms (`PageWindowGrab`,
  fixed). With the address bar above the page the page moves nothing: only the bar does, down to its field's lower
  edge (the strip under the field moves nothing). The titlebar (66 pt, from the empty unified toolbar) lies over the
  whole window's top, and there the window server drags the window by itself wherever AppKit counts nothing as taken:
  a view counts over its frame only when it refuses (`mouseDownCanMoveWindow`), can take focus and overrides
  `mouseDown:`. WebKit's page view does; Chromium's views don't, so `IKCEFPage` keeps an `IKCEFTitlebarGuard` behind
  Chromium's view that does, and never draws, takes a click or takes focus. An empty `NSControl` or a plain refusing
  view does nothing there. `TitlebarDragRegion` asks AppKit for the region (SPI), for the checks.
  The sidebar's and rail's one list (`SidebarOutlineTable`) covers all the room between their top and foot, so a press on
  its empty part (no row under it) drags the window itself (`NSWindow.dragFromEmptyChrome`, the call `WindowDragArea` makes);
  hit-testing there still answers the table, since a view behind it never sees the press. The driver's `hitmap:` prints what
  takes a press over a region (D drags, t is the list's empty space, T a row).
  The address field at rest is not a button but a `WindowDragArea` with `onClick`: a press that moves drags the window
  (so the whole address bar above the page moves it, field included), one that doesn't opens the address; while
  editing the field is a text field and keeps its selection.
- **The Agents group** is a `TabFolder` with `role == .agents` (`BrowserState+AgentsGroup`; optional, nil for every
  other group, so old sessions restore). `agentsFolderID()` finds it, adopts an older "Agent" group tagged purple (named
  Agents, tag cleared), or makes it; it reopens a group that was closed or faded out, so they see where agents work, but
  not one they hid on purpose. Its header (`AgentsGroupHeader`, inside `OutlineGroupHeader`) shows the marks of the
  agents driving its tabs (sparkles when none), a pulsing badge while its agent works, and, collapsed, up to three
  favicons and the count; the Top Tabs chip (`TopBarGroupChip`) leads with the same marks and, collapsed, ends with the
  same favicons and count (`chipWidth(members:)` and `AgentsGroupGlyph.width` / `AgentsGroupAccessory.width` size its
  slot, so change them together). Its color is a fixed rainbow, `AgentsGradient` (`UI/Design/`), wherever a group's color
  shows, and it flows: `RainbowFlow` (`UI/Design/`) is an `NSViewRepresentable` over a gradient layer three sweeps long
  (orange to teal and back and again, so it loops with no seam) moved by two sweeps with one repeating `CABasicAnimation`
  on `position.x` (12 s, 30 fps at most). The render server does all of it: nothing runs per frame and no SwiftUI body
  re-runs. The animation is removed while the window is hidden or covered (occlusion) and with Reduce Motion (then it is
  the still rainbow), and every instance starts at the same point of the period so they flow as one. Never put it in a
  `TimelineView`. Anything that repeats forever and stays on screen is a `RenderServerView` (`UI/Design/`, the base of
  `RainbowFlowView` and `AgentPulseView`: it removes the animation while the window is hidden or `animates` is off), never
  a SwiftUI `repeatForever`, which evaluated the window's views on every frame: the working badge's pulse did
  (`AgentPulse` now), about 20 % of a core in Ikago and 25 points more in WindowServer for as long as an agent had an
  action open (`begin` without `end`); measured with `sample` (the main thread in `ViewGraphRootValueUpdater.render` every
  frame), and 0 % after. `agentpulsechecks` guards it. `RainbowFlow` takes no hits. `rainbowInk()` draws text or a symbol in it (a picture, `drawsPicture`, gets the still
  gradient: a lifted row can't hold an AppKit view). The header and chip are a solid shape, deep black in dark mode and white in light, with plain ink
  (`AgentsLook.fill` / `ink`, `AgentsBackdrop`). The glow is only for work: while an agent is using one of the group's
  tabs (`AgentActivity.isUsing`: driven, not resting, not paused) `AgentsGlow` sits behind the shape, a blurred
  `RainbowFlow(breathes: true)` (it also fades between 45 % and full over 4.5 s) reaching `AgentsLook.reach` past the
  edge, stronger in dark mode, and the shape's own edge is feathered (`AgentsLook.feather`: the fill seen through a
  blurred, slightly smaller copy of itself) so black or white melts into the glow with no hard line. Idle, the glow view
  is not in the tree (so no Core Animation animation runs at all), the edge is crisp, and the shape grows into the room
  the glow took: a row clips, so the sidebar header's shape is inset by `reach` only while the glow shows, and is the
  size of the other groups' pills when idle (`.ikago`, none with Reduce Motion, both ways); the chip's sits in the row's
  margin. The sparkle (no
  agent yet) is `rainbowInk()`. In Top Tabs the line under the group's chip and
  tabs and the active tab's outline are one still rainbow: `SidebarTopTabs.groupSlices` gives each entry its x-range within
  its group (chip slot plus item widths) and `TopBarGroupLine.slice` draws `AgentsGradient.slice` of it.
  **Hide button** (`AgentsHideButton`): while the pointer is over the header or chip, a small round button (20 pt in the
  sidebar, 16 pt in the chip) with Hide Agents Group (`hideAgentsFolder`, as the menu) takes the place of the shut group's
  icons and count (they fade), so nothing moves; an open chip keeps `AgentsHideButton.chipRoom` at its end for it. In the
  sidebar the cell must let its press through to SwiftUI: `OutlineHostingCell.hasTrailingControl` (set for the Agents
  header) returns the host for the trailing 60 pt, as a tab's close button gets. The header also has Hide as an
  accessibility action. The driver's `agentshover:on` shows it without a pointer (`AgentsHideProbe`, DEBUG).
  **New Tab in Group** (`GroupNewTabButton`, `newTab(inGroup:)`): every other group (not live folders) shows a plus the
  same way, at the header's end (before the pill's chevron) and at an open chip's end, in the room `chipRoom` keeps; the
  group's menu has it too. It opens a Home tab at the group's end with the command bar. Only the plus's own span passes
  through the outline (`OutlineHostingCell.groupPlus` from `OutlineGroupHeader.plusSpan`), so the rest of the header
  still opens, shuts and drags. `groupplus:on` shows it; `groupnewtabchecks` clicks it.
  Its context menu is its own (no rename, color or nesting) and has two ways out:
  - **Hide Agents Group** (`hideAgentsFolder`): `isClosed` plus `TabFolder.runsHidden` (optional). The group leaves the
    row, sidebar and rail like any hidden group, but nothing unloads and no agent is stopped (`hideFolder(_:keepingRunning:)`);
    new agent tabs open in it, hidden and awake. Showing it (any `reopenFolder`: the menu, the hidden-groups menu, choosing
    one of its tabs) clears the mark. `isInClosedFolder` is only used to pick the next tab, so hidden pages keep loading.
  - **Close Agents Group** is `hideFolder`, which stops the agents driving its tabs and puts them to sleep; the next
    agent tab reopens the group.
  It sits in the block above New Tab like a pinned group, but its tabs close for real (`isInPinnedFolder` skips it), or
  the agents' tabs would pile up unloaded.
  **When agents are done** (`AgentActivity.finish`: the agent called the `done` MCP tool (`finishActing`; the session stays
  and its next tool call starts a new run), or the session ended with `DELETE /mcp`, which `ikago-mcp` sends when its
  input closes or it is stopped, or the agent sent nothing for `doneAfter`, 5 min; skipped while one of its tabs is
  paused or has an approval waiting): its tabs are released (logged "Finished", not "Stopped by you") and
  `AgentWindDown` fades each window's Agents group out (`hideFolder(keepingRunning:)` in an animation, without the
  hidden-on-purpose mark), then puts its pages to sleep `sleepAfter` (60 s) later unless the person showed it again or an
  agent came back. A group the person is looking at (one of its tabs is on screen) is left alone, since hiding it would
  switch their tab; one hidden on purpose just gets the delayed sleep and stays hidden.
- **Footer cards** (`UI/Sidebar/Footer/`, `SidebarFooter`) sit above the Space switcher in the full sidebar, only while
  docked (`showsSidebarFooter`: not the icon rail, not Top Tabs, not a hidden sidebar), as one family: the media player,
  `AgentPill`, then `SidebarUpdatePill` or `UpdatedPill`, 6 pt apart, all on `footerCard` (the sidebar controls' glass,
  or a solid card in the page's color with glass off; no outline). The agent card opens **in place** (no popovers), like
  the media player (`ChromeModel.showsAgentList`); the update card opens its release notes over the window instead
  (`showsUpdateNotes`, `UpdateNotesSheet`), since a big release doesn't fit a card. Each has Close at its corner on hover
  (`footerClose`), and comes back when it has something new:
  - `AgentPill` shows while an agent drives a tab of the window (never in private windows): the agents' marks, "1 needs
    you" in amber when an approval waits, else the agent's name or "2 agents", on one line with the tab count. It opens
    into `AgentList` (each agent and its tabs, Stop on hover, Show Agent Tabs, Stop All Agents). Close stores the
    overview's `signature` in `ChromeModel.dismissedAgents`; a new agent or approval brings it back, and so does the
    Agents group's Show Agent Status (`BrowserCommands.showAgentStatus`). **Resting:** an agent with no request for
    `AgentActivity.restAfter` (20 s; every MCP message, tool start and end, and resume counts, and a request still being
    answered doesn't go quiet) is in `AgentActivity.resting`, flipped by a Task per agent. Its `AgentBar` (an overlay of the page view,
    `BrowserRootView.agentBar`, so it is centred on the page card whatever sits beside it) goes away (`isResting`: not while
    paused or asked), and so does the pill, but only while the Agents group shows the agents
    (`agentsGroupShowsAgents`: full sidebar or Top Tabs listing groups, group not hidden, all driven tabs in it) or the
    list is open; with the group hidden the pill stays, since it is then the only sign of them (hard rule 8). The tab
    favicon badge stays. Any request or approval brings the cards back at once. Where there is no footer the same
    `AgentPill(floating: true)` is a chip at the window's top right (under the bars in Top Tabs, beside the page assistant
    when it is open; not while the sidebar
    peeks).
  - `SidebarUpdatePill` holds an update that is available, ready, downloading or installing (`Phase.livesInFooter`): its
    ink button is Update (downloads in the background) or, once ready, Restart. Its lines stay short enough for a
    narrow sidebar beside the button: "New update" / "Update ready" over "Version x.y". A downloaded update never restarts
    Ikago by itself: it waits for Restart, and Sparkle installs it when Ikago quits. Progress is the card's second line.
    Close is Later (`UpdatePrompt.later`); Ikago ▸ Check for Updates… brings it back. Checking, up to date, failed and
    an update that needs a new download stay the top-right `UpdateCard`, and so does everything where there is no
    footer.
  - Settings ▸ About keeps an update put away with Later (`UpdatePrompt.available`): its kind, What's New (the same
    `UpdateNotesSheet`, through `showUpdateNotes`; with no card its Update checks again) and Update. Notes are
    Markdown: never show them in a plain-text subtitle.
  - `UpdatedPill`: after an update installed (`WhatsNew`, which `UpdatePrompt.install` fills), "Updated · Version x.y" with
    What's New, which opens `WhatsNewSheet` over the window. Closing it or opening the notes ends it
    (`WhatsNew.dismiss`); Ikago ▸ What's New in Ikago keeps the notes for that version.
- **The rail's line** above New Tab (`RailSectionHandle`) turns into a chevron on hover; a click hides the Space's
  pinned tabs (`setRailPinsHidden`, saved as `SpaceProfile.railHidesPins`, the rail only) and groups
  (`setSpaceGroupsHidden`, shared with the full sidebar) or shows them again, and its menu does each alone. While any is
  hidden the chevron stays, pointing down. Choosing a pinned tab shows the pins again (`reopenFolderIfClosed`). So
  people find it, the chevron shows and nods as the rail comes on screen, then goes back into the line. Under Magnify
  the overlay takes every click over the rail, so the copy's handle is the live one (the rail's steps aside while
  covered); drawn at opacity 0 it wasn't hit-tested, and a click there did nothing.
- **The rail's column** keeps the lights' room (`SidebarRail.lightsHeight`) and the top controls at the top and the foot
  at the bottom; the essentials and the list share what is between. The essentials take at most their own height and
  scroll with faded edges past their share (`OverflowScroll(axis: .vertical)`), the active one kept in view; a fixed
  height there once ran the column up behind the lights and out of the window. `sizingchecks` holds it with 24
  essentials in a short window.
- **The rail's Spaces** column shows only where Spaces is placed (Customize ▸ Icons-only sidebar, top or bottom), one
  button per Space with more than one; not placed, the rail has none (switch with a swipe or the shortcuts).
- **The groups bar** (`SidebarGroupsBar`) sits at the foot of the essentials row whenever the Space lists groups, so it
  floats with the grid. On hover: Fold / Unfold every group (`BrowserState.setSpaceGroupsOpen`), Tuck Groups Away
  (`setSpaceGroupsHidden`, saved as `SpaceProfile.hidesGroups`) and Hide All Groups (`TabGroupsMenu.hideAll`, the Tab
  Groups menu's own Hide All: each group hides as its own Hide does, the Agents group as `hideAgentsFolder`, and they
  come back from the menu). Tucked-away groups leave `sidebarOutline` (so ⌃Tab skips
  them) but their pages keep running; pins placed after them stay. Choosing a tab inside one (`select` →
  `reopenFolderIfClosed`) shows the groups again; while hidden there is no bar: the line above New Tab reads
  "N groups hidden" in its middle for a moment, then on hover, and a click shows them (`OutlineNewTabRow`). Views in a
  list row see no presses: the list's `onClick` gives the row and how far down it the click was, and only below
  `OutlineNewTabRow.lineBand` is it New Tab.
- **Context menus:** one view per thing, used everywhere it shows: `TabContextMenu` and `SelectedTabsMenu`
  (`TabList/TabContextMenu.swift`) for the sidebar row, Essentials tile, Top Tabs, rail and split chips;
  `FolderContextMenu` (`Groups/FolderContextMenu.swift`) for the group header, Top Tabs chip and rail; `SpaceContextMenu`
  (`Spaces/SpaceBar.swift`). Order: open → organize (pin, split, group, Space) → state (mute, sleep) → copy → close or
  delete last (`role: .destructive` only when something is lost). Every item is a `MenuButton`/`SymbolMenu` with a symbol
  from `MenuSymbol` (`UI/Design/MenuSymbols.swift`), never a literal, so an action looks the same in every menu. Items
  that can't apply are left out, not greyed. Rare items go in a submenu ("More").
- **Spaces** are made and edited in one sheet (`SpaceSheet`, from New Space… or Edit Space…): name, icon, color, engine
  (`SpaceProfile.engine`, see engines.md) and logins (through `setSpaceShared`, which puts the Space's pages to sleep).
- **Icons and colors** are picked the same way for groups (`GroupAppearanceEditor`) and Spaces (`SpaceSheet`, Settings'
  Space theme): `IconChoiceGrid` (one symbol list, plus an emoji) and `ColorChoiceRow` (presets, then a rainbow that opens
  `CustomColorPicker`, which ends with Done). Settings' Space theme is one row: Light and Dark first, each opening
  `CustomColorPicker` for that mode's color, and Reset, then the presets without the rainbow. A group's own color is "#RRGGBB" in `TabFolder.tag` (`TabFolder.color`); a Space's is made into
  its light and dark tints by `SpaceColors(tint:)`. `SpaceProfile.symbol` may be an emoji: draw it with `SpaceIcon`, and
  in menus with `SpaceMenuLabel` (menus draw symbols only).
- **Collapsed Space dots.** Clicking the dot of the Space already shown (`SpaceBar.choose`, with `toggleCollapsed`; also
  Collapse Other Spaces / Show All Spaces in a dot's menu and as an accessibility action) folds the other Spaces into
  small dots (9 pt wide with no gap between them, 5 pt, a dot under the pointer grows to 7 and takes the Space's name as its tooltip and
  accessibility label) while the current one stays a 30 pt icon with 3 pt either side, so many Spaces keep to the room of one. The choice is
  `BrowserPreferences.spacesCollapsed` (optional, nil = all shown, as before) through `BrowserState.spacesCollapsed`: it
  is saved because a person who folds the row wants it to stay folded. Clicking a small dot switches to its Space and
  the row follows (the old current one folds, the new one opens, on `.ikago`; none with Reduce Motion for the toggle).
  The icon rail's Spaces column shares the setting: folded, it shows the current Space alone (no dots, a column has
  no room to spare), and a Space is dragged to a new place only while they all show.
  Reordering takes each dot's own length (`spaceReorder(extents:)`): the nearest slot wins, and the dots passed move by
  the dragged one's length. Tabs still drop on a small dot.
- **Space order** is `BrowserState.spaces` (`moveSpace`). The sidebar dots, the rail's column and Manage Spaces' rows
  reorder with `spaceReorder` (`Spaces/SpaceReorder.swift`): a high-priority drag on the icon's button, so a click still
  switches and tabs still drop on it; the others make room by offset and the order changes once, on release. Manage
  Spaces (`ManageSpacesCard`, `ChromeModel.showManageSpaces`) is reached from every Spaces menu, the Space menu of Top
  Tabs and Tab ▸ Manage Spaces…; it steps aside while New or Edit Space is open over it. Its rows are buttons: a
  plain `onTapGesture` there doesn't answer the driver's synthetic clicks (`pointerdrag`).
- **Empty Essentials box:** closable (`BrowserPreferences.hidesEmptyEssentialsHint`, Settings ▸ Essentials shows it
  again); hidden, an empty grid takes no height and tabs reach Essentials through Add to Essentials.
- **The list's scroller** starts under the essentials grid (`scrollerInsets.top`, set from `essentialsHeight`).
- **No line under the essentials:** AppKit puts a scroll pocket (a blur with a hard edge) under the floating essentials
  row. `OutlineScrollView.hideScrollPocket` hides what AppKit adds beside the clip view and scrollers, except the
  container that holds the floating row itself (it covers the whole list): hiding that too hides the grid.
- **New Tab row** (`OutlineNewTabRow`): the line with 8 pt either side, then a faintly filled row (fainter than a
  hovered tab) at a tab row's height, 2 pt above the first tab like any row (`OutlineNewTabRow.height`).
- **The groups bar** is 20 pt and sits in the room the grid leaves under its last tiles (`SidebarEssentials.barOverlap`),
  so the groups have a little air under the grid. With the groups hidden there is no bar, and the space under the grid
  is 4 pt less than `after`, so the note on the line sits midway between the tiles and the tabs. Nothing may draw past a
  list row's bounds: the row clips it.
- **Nothing in the sidebar is cut hard.** A row wider than the sidebar never widens the column (it pushed every row off
  the leading edge): the bottom row scrolls inside its glass (`OverflowScroll`, `UI/Design/`), faded at whichever edge
  has more, with the active Space's dot centred. Only the bottom row: the top row fits by its own rules (`topRowFit`),
  and a group there given the scrolling fallback shrank to a sliver beside the lights (`sizingchecks` covers it). The tab list fades out over its last 18 pt while rows go on below
  (`OutlineScrollView.updateBottomFade`, oriented by the layer's own geometry). Names (address, groups, bookmark
  folders, the agents' card) fade at their end (`fadeTruncated`), never "…". Footer cards drop their icon before words.
- **Nothing hidden goes out of reach.** Hiding pinned tabs or groups always leaves a way back on screen, in every layout:
  the rail's section handle, or the outline's line with its note. With Top Tabs or New Tab off the line still shows
  when it is the only way back (`SidebarOutlineList.keepsLine`). `hiddenreachchecks` walks layouts × group placement
  × essentials × New Tab × what is hidden, by the probes' presence (`LayoutChecks.isPresent`). A list row is never
  0 pt tall: AppKit asserts, and an exception inside a SwiftUI update was swallowed and left Observation to crash
  later (test runs now crash on exceptions, `NSApplicationCrashOnExceptions`).
  A list cell's view is made once, outside any body: the rail builds its cells inside `ReadsState`, so they follow the
  state they read (built plainly, the divider kept its New Tab tile after Top Tabs took it away and the row shrank).
  Each row reports content taller than itself (`LayoutChecks.cutRows`, measured on its own at the row's width), and
  `hiddenreachchecks` fails on any, also with pins and groups hidden first and the setup changed under them.
- **The bottom row's controls** reorder by dragging (`chromeItemReorder`, `UI/Toolbar/ChromeItemReorder.swift`): only
  widths are measured and positions summed from the row's order (a measured position includes the control's own
  offset and feeds back into it). The others slide aside by the dragged one's width, and the new place is saved to
  `chromeLayout.sidebarBottom` on release. The Space dots are `fixed`: their drag reorders the Spaces, but they slide
  aside like the rest, and while another control is dragged they fold to the active Space's (`spaceDotsFolded`). The
  centered row changes width then, so the dragged control is placed from its start on screen (`ChromeItemDrag.origin`)
  less the row's start now.
- **Page tools.** New profiles place Bookmarks, Notes and the Page Assistant (`ChromeLayout.tools`) in the bottom row
  and at the rail's foot with the address in the sidebar (`addressInSidebar`), and with it in a bar (Top Tabs, above
  the page) after Site & Extensions in the bar's right side (`addressInBar`; the sidebars then leave them out, so Top
  Tabs' icon sidebar doesn't repeat them).
  The Assistant draws only while Page assistance is on. Saved layouts are never filled in: the pages stay in the menus
  and the command bar. Right-clicking the Bookmarks, Notes, History or Downloads button (`ChromeItem.pinnablePage`)
  offers Pin as Tab, or Show Pinned Tab (`BrowserState.pinPage`): one pinned tab per page and Space, a tile with
  Essentials (a row without them, and under Top Tabs), the page's SF Symbol as its icon. Notes with a tab of its own
  shows it instead of the card. The command bar has the same four commands (`pinPageNamed:`). `toolpinchecks`.
- **⌘1–⌘9** choose `numberedTabs`: the tabs in sight, Essentials then the list's rows, with no number for a folded
  group's tabs and one per split row. The badges (`TabNumbers`) and the shortcut use the same list; ⌃Tab still goes
  through every tab (`navigationOrder`).
- **Chats section** (`Browser/Chats/`, `BrowserState+Chats`, `UI/Sidebar/Chats/`): pinned tabs on an AI chat site
  (`ChatSites`: the known hosts and Ikago's `ikago://assistant`, each with a tint) the person put in the section. A chat
  is a pinned tab with `TabItem.inChats` (saved as the optional `SavedTab.chat`; cleared when it is unpinned, so a damaged
  session can't leave an unpinned chat). It is in no other pin list (`pinnedTabs`, the grid), and `movePin`,
  `removeFromChats` and unpinning put it back. Closing one sleeps it, as a pinned tab does. There is no offer on the first
  pin and no auto-moving: Add to Chats is in the tab's menu (and the Tab menu and command bar) for tabs `ChatSites`
  matches. The section's place is `BrowserPreferences.chatsPosition` (`ChatsPosition`: top, below Essentials (unset), above
  the tabs, bottom; an unknown value reads as the default), `chatsCollapsed` and `chatsHidden`, all optional. In the full
  sidebar it is one row of the list (`Row.Kind.chats`, `Target.chat(before:)`), built only when `listsChats`, and the one
  drop rule covers it: the header drags the section (the row's drop sets the position, `chatsPosition(for:at:)`), a tab
  dropped on the chats joins, a chat dropped outside leaves (`.essential`/`.before` as for any pin). Its height and what is
  under a point come from the state (`ChatsLayout.height`, `spot`: a chat's upper half is before it), never from
  measuring. In the full sidebar the section is a quiet header (`message.fill`, "Chats", a chevron, New Chat at its end: a
  menu of `ChatSites.starts`, `newChat(at:)`) and compact rows (`ChatRow`: a 30 pt `TabRowView` with no sleeping dim and
  the time it was last used, `TabItem.lastUsed`, saved as the optional `SavedTab.used`, set as a tab comes to or leaves
  the front). Show Background in its menu (`chatsCard`, optional, unset: none) puts the header and chats on one soft card.
  At `.top` the section has `ChatsLayout.lead` above it, the gap the Essentials' band leaves under the address field.
  The header takes the click (fold) in the list, except New Chat; the rows are the row's own controls (`hitTest`). Hidden,
  a 22 pt line with the glyph (`show-hidden-chats`) stays and shows the section on a click; Move Up/Down and Hide Chats
  Section are in the header's menu (`ChatsSectionMenu`); Hide Chats Section is in the Tab menu and command bar too. Folded, the header carries the
  chats' news added up (`chatsAttention`); ⌘1–⌘9 skip folded chats. **Icon sidebar:** the same row as a column (a header
  tile with the glyph, then a tile per chat; `SidebarRail+Chats`, `ChatsLayout.railHeight`), scrolling with
  the rest. **Top Tabs** (`chatsInTabRow`, or with Essentials the icon sidebar's column): after the pinned tabs, a Chats
  chip (`top-chats-chip`: click folds, hidden it shows again) then the chats as pinned tabs in the strip, which already
  scrolls with faded edges. `chatschecks` (the driver's
  `chatsdemo:<full|rail|top[,tabrow]>[,top|above|bottom][,folded][,hidden][,card][,real]` seeds sleeping chats for
  windowshots; test chats use a favicon address that refuses locally, never the network, unless `real`).
- **Closing** the active tab goes to its opener, then its split partner, then right, then left. ⌘⇧T reopens the last
  closed tab or window in its place.

## Traps

- **Never use AppKit's proposed drop level.** In gap mode AppKit offers each gap at the deepest level it could belong to
  (it tells levels apart by the pointer's x, and the rows have no indentation), so the gap above a group came as "end of
  the open group above". The pointer and the rows on screen decide (`target`), and one gap has one meaning.
- **Set the drop place every time AppKit asks.** It puts its own guess in place before `validateDrop`; returning early
  for an unchanged target let its guess show. It also asks only when its guess changes: hence the `draggingUpdated`
  hook.
- **A drop lands where its gap showed.** When AppKit hands the drop over, the gap may be closing and the rows under the
  pointer moving back; reading the pointer again there landed elsewhere.
- **Find a drop's place in the model by the row it goes before, never by index.** The rail leaves rows out and tabs
  travelling with the dragged one shift every index.
- **The outline holds only rows on screen:** a shut group has no children for AppKit. Its rows come and go with
  `insertItems`/`removeItems` as it opens and shuts; the data source says the new rows before the outline is told
  (`update`). A row moved out of a shut group the outline still held was shown twice.
- **Rows that stay keep their views:** move them with the outline's `moveItem`. Reloading or remove-and-insert made
  new views that drew empty for a moment.
- **A drop closes AppKit's gap at once, then moves the rows** (`takeDrop`). Moving rows while the gap was open left
  AppKit's gap row pointing at rows that had moved, and a later drag crashed in `NSTableRowHeightData setGapRow:`. The
  gap's motion still on the rows goes with it, or a moved row slid on from its old place.
- **A list's rows never change while a drag from it is under way** (`isDragSource`, from AppKit's start of the session
  to its end). As the source, AppKit takes the dragged row's space out during the drag and gives it back at the end by
  its old row; rows changed before that crashed it (`_doDraggingEndedForGapStyle`, `setGapRow:`), with no crash
  report. A drop anywhere can change them: on this list, the list above the essentials, the grid, the page. So the
  list holds its rows (`show`) and catches up when the session ends (`dropFinished`); a drop on the list itself moves
  rows then too, and a drag from elsewhere after `concludeDragOperation`. Pretend drags have no source, so only a hand
  drag covers this.
- **AppKit's `performDragOperation` runs first,** then the list takes a drop it refused (`takeDrop`): its check reads
  its last `validateDrop`, skipped when only the pointer moved. Skipping AppKit's perform left its drop state behind,
  and the next `moveItem` raised.
- **A row's look follows its place:** indent and card come from where it is now (`place(rebuilding:)`), so a row moved
  out of a group stops looking like a member.
- **Tell the outline when a row's height changes** (`noteChangedHeights`). Stale cached heights crashed inside AppKit
  when a drag opened its gap. Changes the model makes together with row changes (the essentials row's height differs
  with the groups shown or tucked away) are noted inside the same animation, before the rows are inserted
  (`update(to:)`): noted after it, with no duration, the list relaid its rows at once under rows still sliding in, so
  the new groups overlapped (no gap between them) and all jumped when the slide ended.
- **One list, never two.** A second list above the essentials crashed AppKit three ways: rows changed in the list a drag
  came from, a list emptied by its only row being dragged out (AppKit divided by its height), and a list resized while
  it was a drag's source. Everything the sidebar lists is a row of the one outline.
- **Don't draw your own drop slots, hidden source rows or highlights** over the outline. They flickered and crashed;
  the outline's own gap (and its highlight for a drop into a shut group) is the indicator.
- **Run AppKit drag handling on the main queue,** not inside a Swift task's job: that corrupted the executor and
  crashed.
- **Views in cells never use `isolated deinit`:** freed from AppKit's autorelease pool, it crashed in the runtime.
- **Draw drag images with `ImageRenderer`,** never `cacheDisplay`, which leaves SwiftUI text out.
- **Rail hover state changes only through `RailHoverModel`'s graph.** AppKit doesn't send exit events when a window
  covers the rail or the rail slides away, so a second path left the wide rail stuck open.
- **Never swap Spaces while a list is on screen** during the Space swipe; that was the visible pop.
- **The Space swipe pages the Space's content, never the window** (`SpaceSwipe`, one per window in `ChromeModel`,
  `@Observable` and read only by `SpaceSwipeContent`; the gesture is the window's own `SpaceSwipeGesture`, one local
  scroll monitor for the window and its child windows (Magnify's overlay), which starts only over a
  `SidebarSpaceSwipe` marker (the full sidebar, the rail, their hover copies) and calls `begin`, `track`, `end`;
  checks call the same). The gesture was once each marker's own: Magnify's window takes the pointer, so a swipe
  started over its copy of the rail, and that copy closed as the swipe began, taking the gesture with it (the swipe
  sprang back). Magnify steps aside while `SpaceSwipe.isBusy` (`RailHoverModel.isSwiping`) and its timer keeps
  running, so it comes back under the still pointer. The window, the sidebar's frame,
  its top row and foot stay put: an earlier version slid the whole window beside a picture of the next Space's, and
  the window went blank while that picture was built. While the fingers move: the list follows them and the next
  Space's list comes in beside it, live (`SpaceSwipeContent` draws the same view for `BrowserState(previewing:of:)`, a
  read-only copy that shares the real tabs, sets its Space and tab directly rather than through `switchSpace`, never
  saves and doesn't count as a visit; the copy gets its own `ChromeModel` and no commands); the pages' surface moves
  the same share of its own width (`SpacePageSwipe`, by `sublayerTransform`, clipped to the card) with the next Space's
  page beside it, live: its own view, lent into a holder one page over (`WebContentViewController.lendPage`, moved
  within the window, never out of it; a page asleep wakes), so it has drawn before it is in sight and on landing is
  the very view the panes take (pictures were tried: engines don't draw a parked page, so they came after the swipe);
  and the backdrop's tint
  blends toward the next Space's (`WindowBackgroundView.blendTint`). Past a third (or a flick) everything carries on
  together on one curve (SwiftUI `timingCurve` for the lists, the same `CAMediaTimingFunction` for the pages and the
  tint). While the fingers are down the list follows them live but never faster than 2,000 points a second
  (`SpaceSwipeGesture.fastestFollow`, paced by the events' times): the system speeds a fast flick's scroll amounts up,
  and followed as they came they carried the list the whole way before the fingers lifted, so the Space changed at
  once with nothing left to land (`spaceswipechecks` flicks hard and checks the list fell short and the landing runs).
  Checks stamp their made-up events with the time, or the pacing reads them as instant. On lift the landing leaves at
  the fingers' speed toward where it goes, within 600 to 2,000 points a second (`slowestLanding`, `fastestLanding`),
  and eases in, never dipping as the fingers let go; it takes 0.12 to 0.2 s however much is left (`shortest`,
  `longest`), quicker than the system's own Space swipe, whose 0.3 s is felt as a wait. The gesture picks its direction once, after 14 points of travel: sideways only
  when it leans well across (2.2 to 1); otherwise it stays the list's scroll until the fingers lift, so scrolling a
  long list that drifts sideways never turns into a swipe (`spaceswipechecks`). The swipe keeps its own time (a `Task` of the same length) rather than waiting
  for SwiftUI's `withAnimation` completion: a sidebar rebuilt meanwhile (a layout or hover mode changed) may never call
  it, and the swipe stayed half done, the next page lent and every later swipe refused. A gesture view leaving the
  window mid-gesture cancels its swipe. `spaceswipechecks` changes the sidebar mid-swipe both ways. Not a spring: a
  spring's tail is still moving when SwiftUI calls it done, and the hand-over then snaps by a few points. Only
  `SpaceSwipeShift`/`SpaceSwipeClip` read the offset, so the lists move each frame without being built again. The
  fingers' travel is the full sidebar's width in every layout, and each column (the full list, the rail's, Show Names'
  panel) moves that share of its own width (`visualEffect`), so the 64 pt rail asks the same swipe as the full sidebar.
  The rail's essentials and list are one column (`spaceColumn`), each Space's with its own heights, as the full
  sidebar's list is. Magnify's icons step aside while a swipe moves (they are placed where the tiles rest). Only
  then does the window become that Space (`land`): `switchSpace` without animation, the pages shown at once without
  the push (`WebContentViewController.showSpaceNow`), the colors put on without easing, and the page's picture kept
  over it and faded once the page has drawn (a page asleep there: once it has loaded, three seconds at most). Otherwise it
  springs back. At the first and last Space the list gives `edgeGive` points and nothing wraps (the shortcuts still
  wrap). The capsule appears when the Space changes, never while tracking. Reduce Motion: nothing follows the fingers;
  the Space changes on lift. Moving by click or shortcut still pushes only the page (`SpacePageTransition`;
  `transitionchecks` records it). `spaceswipechecks` drives `begin/track/end` in all three layouts (the window itself
  unmoved, the neighbour's list beside, the page the same share, nothing switched while tracking, snap back, commit,
  flick, the ends, Reduce Motion, no jump while the fingers move or as the switch carries on, the hand-over unchanged);
  `IKAGO_SHOTS=<folder>` saves mid-swipe windowshots. Frame checks need an unlocked screen.
- **The Space capsule** (`SpaceCapsule`, `SpaceCapsuleView`, one per window in `ChromeModel`) names the Space the window
  just switched to: the shell's `onChange(of: activeSpaceID)` feeds it, so every way of switching (click, shortcut,
  swipe, menu, a deleted Space) shows it, and a restore or a new window, which set the Space before the view exists,
  don't. It is an overlay on the page's card (`pageView`, so centred on the page in every layout and above both engines'
  views, below the shell's cards and sheets), takes no pointer, and VoiceOver gets an announcement of the name. A second
  switch inside its hold swaps the text in place and restarts the hold. A swipe shows it as the fingers let go
  (`SpaceSwipe.onCommit`, in the next Space's colors: `SpaceCapsule.colors`), not after the motion; it comes in on
  `ikagoQuick` and goes on `ikago`. `spacecapsulechecks` runs first in a launch.
- **Split panes:** never `removeArrangedSubview`, and a parked view goes back to autoresizing (Auto Layout sized it
  0×0). Corner flipping follows the view's own `isFlipped`, not the layer's.
- **Tab drags never use plain text** on the pasteboard: web views would take it.
- Checks: `groupsmotionchecks` captures the window while groups show again, fold and open (pill spacing at every frame,
  no jump at the end), and covers Hide All Groups and the color edge. `spacebarchecks` covers the collapsed Space dots (the
  row's drawn motion, saving, switching from a small dot, the reorder rule); `agentpulsechecks` the badge pulse's cost;
  `glasslaunchchecks` (first in a launch) that the selected row's glass is drawn from the first frames as after a toggle. `outlinechecks` tests the rule without the list. `outlinebugchecks`, `outlinedropchecks`,
  `outlinedragchecks`, `outlinestresschecks` and the `rail…` variants drive the real outline with a pretend drag;
  `IKAGO_SHOTS=<folder>` saves window shots of the bug cases. The stress run checks every drop against the rule and
  the outline against the model. A pretend drag goes through `draggingEntered` to `performDragOperation` and
  `concludeDragOperation` (or `draggingExited`), as AppKit's do: `validateDrop` and `acceptDrop` alone leave AppKit's
  gap state behind and crash a later drag. Give each run its own `IKAGO_TEST_PROFILE`: the default one is shared and
  keeps groups from earlier runs. Crash walks drag in the list too (`sidebardrag`). `railhoverchecks` drives the hover
  machine with a pretend pointer (the driver's `railseed:<n>` and `railhoverat:<points>,<png>` save the window with the
  islands over it for looking at them).
