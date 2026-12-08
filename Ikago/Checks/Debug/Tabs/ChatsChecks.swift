#if DEBUG
import AppKit

/// The Chats section: which tabs can join, membership and the section's place, fold and hiding saved and restored (an
/// old session too), a hidden section always shown again from somewhere, the chats laid out without overflow in the full
/// sidebar, the icon sidebar and Top Tabs, unread badges on a tile and on the folded header, and the drags that reorder
/// the chats or move the section, in the model and in the real list. Every page is a sleeping tab (never loaded).
@MainActor
enum ChatsChecks {
    private static let sites = [
        "https://chatgpt.com/c/1", "https://claude.ai/chat/2", "https://gemini.google.com/app/3", "https://www.perplexity.ai/search/4",
        "https://copilot.microsoft.com/chats/5", "https://chat.mistral.ai/chat/6", "https://chat.openai.com/c/7", "ikago://assistant",
    ]

    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST chats \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        func settle(_ ms: Int = 700) async { try? await Task.sleep(for: .milliseconds(ms)) }
        let state = browser.state, original = state.snapshot()
        defer { state.apply(original); print("IKTEST chatschecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)") }
        // Only this check's tabs and no groups, whatever an earlier suite in the same run left (the restore above puts them back).
        state.folders = []
        state.tabs = state.tabs.filter { $0.id == state.activeTabID }
        state.setSpaceGroupsHidden(false)
        state.sidebarVisible = true
        state.browserPreferences.sidebarCompact = nil

        // Which tabs can join.
        let matches: [(String, Bool)] = [
            ("https://chatgpt.com/", true), ("https://www.chatgpt.com/c/x", true), ("https://claude.ai/new", true), ("https://gemini.google.com/app", true),
            ("https://perplexity.ai/", true), ("https://copilot.microsoft.com/", true), ("https://chat.mistral.ai/chat", true),
            ("https://chat.openai.com/", true), ("ikago://assistant", true),
            ("https://notclaude.ai/", false), ("https://claude.ai.example.com/", false), ("https://google.com/", false),
            ("https://example.com/?claude.ai", false), ("ikago://settings", false), ("about:blank", false), ("", false),
        ]
        for (url, expected) in matches { check(ChatSites.matches(url) == expected, "\"\(url)\" \(expected ? "is" : "is not") a chat site") }

        // The fixture: a page to look at, loose tabs, and sleeping chats (their icons point at nowhere: nothing leaves the Mac).
        let home = state.newTab(url: "about:blank#chats-home")!
        state.select(home.id)
        let plain = state.newTab(url: "https://plain.invalid/", select: false)!
        func sleeping(_ url: String) -> TabItem {
            let tab = state.newTab(url: url, select: false)!
            tab.isHibernating = true
            tab.faviconURL = URL(string: "http://127.0.0.1:9/chat.ico")
            return tab
        }
        let candidates = sites.map(sleeping)
        full(state)
        await settle()
        check(state.chatTabs.isEmpty && !state.sidebarOutline.rows.contains { $0.isChats }, "no chats, no section")

        // Add and remove.
        check(state.canAddToChats(candidates[0]) && !state.canAddToChats(plain), "a chat site's tab can join, an ordinary tab can't")
        state.addToChats(plain.id)
        check(!plain.inChats && !plain.pinned, "Add to Chats leaves a tab that isn't on a chat site alone")
        state.addToChats(candidates[0].id)
        let first = candidates[0]
        check(first.inChats && first.pinned && state.chatTabs.map(\.id) == [first.id], "Add to Chats pins the tab into the section")
        check(!state.pinnedTabs.contains { $0.id == first.id } && !state.sidebarGridPinnedTabs.contains { $0.id == first.id }, "a chat isn't an Essentials tile or a pinned row")
        check(!state.canAddToChats(first), "a chat can't be added twice")
        let rows = state.sidebarOutline.rows
        let grid = rows.firstIndex { $0.kind == .essentials }, chatsRow = rows.firstIndex { $0.isChats }
        check(chatsRow == grid.map { $0 + 1 }, "the section sits just below Essentials by default")
        check(!rows.contains { row in row.tabIDs.contains(first.id) && !row.isChats }, "the chat is in no other row")
        check(state.orderedSidebarTabs.contains { $0.id == first.id }, "⌃Tab visits the chat")
        state.select(first.id)
        browser.closeTab(first.id)
        await settle(300)
        check(state.tab(first.id) != nil && first.inChats && first.isHibernating, "closing an open chat only puts it to sleep, as for any pinned tab")
        state.removeFromChats(first.id)
        check(!first.inChats && first.pinned && state.pinnedTabs.contains { $0.id == first.id }, "Remove from Chats leaves it pinned, as Pin Tab makes it")
        check(!state.sidebarOutline.rows.contains { $0.isChats }, "with no chats the section goes")
        state.togglePin(first.id)
        check(!first.pinned, "Unpin Tab leaves an ordinary tab")
        state.addToChats(first.id)
        state.togglePin(first.id)
        check(!first.pinned && !first.inChats, "unpinning a chat takes it out of the section")

        // Six chats for the rest.
        for tab in candidates { state.addToChats(tab.id) }
        let chats = state.chatTabs
        check(chats.count == candidates.count && chats.map(\.id) == candidates.map(\.id), "chats keep the order they joined in")
        await settle()
        for tab in candidates { check(browser.content.controller(for: tab.id)?.page == nil, "the sleeping chat \(tab.url.prefix(24)) loaded nothing") }

        // Position.
        func order() -> [String] {
            state.sidebarOutline.rows.map { row in
                switch row.kind {
                case .essentials: "essentials"
                case .divider: "divider"
                case .chats: "chats"
                case .group(let id): "group:" + id
                case .tabs(let ids): "tabs:" + ids.joined(separator: ",")
                }
            }
        }
        let anchor = state.newTab(url: "https://pinned.invalid/", select: false)!
        state.movePin(anchor.id, intoGrid: false)
        let tail = state.newTab(url: "https://tail.invalid/", select: false)!
        for (position, expected) in [
            (ChatsPosition.top, ["chats", "essentials", "tabs:" + anchor.id, "divider"]),
            (.belowEssentials, ["essentials", "chats", "tabs:" + anchor.id, "divider"]),
            (.aboveTabs, ["essentials", "tabs:" + anchor.id, "chats", "divider"]),
            (.bottom, ["essentials", "tabs:" + anchor.id, "divider"]),
        ] {
            state.setChatsPosition(position)
            let now = order()
            let ok = position == .bottom ? Array(now.prefix(3)) == expected && now.last == "chats" && now.contains("tabs:" + tail.id) : Array(now.prefix(4)) == expected
            check(ok, "position \(position): \(now.prefix(5).map { String($0.prefix(14)) })")
        }
        state.setChatsPosition(.top)
        let lead = ChatsLayout.lead(state)
        check(lead > 0 && ChatsLayout.spot(inRow: CGPoint(x: 40, y: lead - 2), state: state) == .header
              && ChatsLayout.spot(inRow: CGPoint(x: 40, y: lead + ChatsLayout.header + 10), state: state) != .header,
              "at the top the card sits under a band, as Essentials do under the address field")
        state.setChatsPosition(.belowEssentials)
        check(ChatsLayout.lead(state) == 0 && state.browserPreferences.chatsPosition == nil, "the default position is saved as nothing, and needs no band")
        state.moveChatsSection(by: -1)
        check(state.chatsPosition == .top, "Move Up goes to the top")
        state.moveChatsSection(by: -1)
        check(state.chatsPosition == .top, "Move Up at the top stays")
        state.moveChatsSection(by: 1); state.moveChatsSection(by: 1); state.moveChatsSection(by: 1)
        check(state.chatsPosition == .bottom, "Move Down three times reaches the bottom")
        state.moveChatsSection(by: 1)
        check(state.chatsPosition == .bottom, "Move Down at the bottom stays")
        check(ChatsPosition.allCases.allSatisfy { $0.moved(by: 1)?.moved(by: -1) ?? $0 == $0 }, "positions step both ways")

        // Collapse, and hide.
        state.setChatsPosition(.belowEssentials)
        let open = state.sidebarOutline.rows.first { $0.isChats }
        check(open?.isOpen == true && open?.tabIDs.count == candidates.count, "an open section lists its chats")
        state.setChatsCollapsed(true)
        let folded = state.sidebarOutline.rows.first { $0.isChats }
        check(folded?.isOpen == false && folded?.tabIDs.count == candidates.count && ChatsLayout.height(state) == ChatsLayout.header, "a folded section is its header")
        check(state.numberedTabs.allSatisfy { numbered in !state.chatTabs.contains { $0.id == numbered.id } }, "⌘1–⌘9 skip folded chats")
        state.setChatsCollapsed(false)
        check(state.numberedTabs.contains { $0.id == candidates[0].id }, "⌘1–⌘9 number open chats")
        state.setChatsHidden(true)
        let hidden = state.sidebarOutline.rows.first { $0.isChats }
        check(hidden != nil && hidden?.tabIDs.isEmpty == true && ChatsLayout.height(state) == ChatsLayout.hiddenLine, "a hidden section leaves its slim line in the list")
        check(!state.orderedSidebarTabs.contains { $0.inChats }, "⌃Tab skips hidden chats")
        state.select(candidates[1].id)
        check(!state.chatsHidden, "choosing a chat from anywhere shows the section again")
        state.select(home.id)

        // Saved and restored.
        state.setChatsPosition(.aboveTabs)
        state.setChatsCollapsed(true)
        state.setChatsHidden(true)
        let saved = state.snapshot()
        let decoded = (try? JSONDecoder().decode(Session.self, from: JSONEncoder().encode(saved))) ?? Session()
        let other = BrowserState(store: SessionStore(directory: SessionStore.testDirectory.appending(path: "ChatsRestore")))
        defer { other.saveTask?.cancel() }
        other.apply(decoded)
        check(decoded == saved && other.chatTabs.count == candidates.count && other.chatTabs.allSatisfy { $0.pinned }, "chats come back from the saved session")
        check(other.chatsPosition == .aboveTabs && other.chatsCollapsed && other.chatsHidden, "the section's place, fold and hiding come back")
        state.setChatsPosition(.belowEssentials); state.setChatsCollapsed(false); state.setChatsHidden(false)
        check(state.browserPreferences.chatsPosition == nil && state.browserPreferences.chatsCollapsed == nil && state.browserPreferences.chatsHidden == nil,
              "undone, the section's settings are saved as nothing")
        let old = Data(#"""
            {"tabs":[{"id":"t1","url":"https://claude.ai/","title":"A","pinned":true},{"id":"t2","url":"https://a.test/","title":"B","pinned":false}],
             "active":"t2","closed":[],"history":[],"theme":"mist","search":"duckduckgo","sidebar":true}
            """#.utf8)
        let loaded = (try? JSONDecoder().decode(Session.self, from: old))?.repaired()
        let older = BrowserState(store: SessionStore(directory: SessionStore.testDirectory.appending(path: "ChatsOld")))
        defer { older.saveTask?.cancel() }
        if let loaded { older.apply(loaded) }
        check(loaded != nil && older.chatTabs.isEmpty && older.tabs.first { $0.id == "t1" }?.pinned == true && older.chatsPosition == .belowEssentials
              && !older.chatsHidden && !older.chatsCollapsed, "a session from before Chats loads with every pin where it was")
        var future = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(state.browserPreferences))) as? [String: Any] ?? [:]
        future["chatsPosition"] = "somewhere-new"
        future["chatsHidden"] = true
        let prefs = (try? JSONSerialization.data(withJSONObject: future)).flatMap { try? JSONDecoder().decode(BrowserPreferences.self, from: $0) }
        check(prefs?.chatsPosition == .belowEssentials && prefs?.chatsHidden == true, "a position this version doesn't know reads as the default")
        var damaged = saved
        damaged.tabs[0].chat = true
        damaged.tabs[0].pinned = false
        let repaired = BrowserState(store: SessionStore(directory: SessionStore.testDirectory.appending(path: "ChatsDamaged")))
        defer { repaired.saveTask?.cancel() }
        repaired.apply(damaged)
        check(repaired.tabs.first { $0.id == damaged.tabs[0].id }?.inChats == false, "a chat that isn't pinned is no chat")

        // The model's drops: reorder, join by dropping, refuse, and leave.
        func row(_ tab: TabItem) -> [SidebarOutline.Row] { [SidebarOutline.Row(kind: .tabs([tab.id]))] }
        let ids = state.chatTabs.map(\.id)
        check(state.moveSidebarRows(row(state.chatTabs[3]), to: .chat(before: ids[1])), "a chat dropped on the chats moves")
        check(state.chatTabs.map(\.id) == [ids[0], ids[3], ids[1], ids[2]] + Array(ids[4...]), "it goes before the tile it was dropped before")
        check(state.moveSidebarRows(row(state.chatTabs[0]), to: .chat(before: nil)) && state.chatTabs.last?.id == ids[0], "dropped after the last tile it goes last")
        check(state.moveSidebarRows(row(state.chatTabs[0]), to: .chat(before: state.chatTabs[0].id)), "a chat dropped on itself stays")
        let joiner = sleeping("https://claude.ai/chat/joiner")
        check(state.acceptsSidebarRows(row(joiner), at: .chat(before: nil)) && !state.acceptsSidebarRows(row(plain), at: .chat(before: nil)),
              "the chats take a chat site's tab and refuse any other")
        check(state.moveSidebarRows(row(joiner), to: .chat(before: ids[1])) && joiner.inChats && state.chatTabs.firstIndex { $0.id == joiner.id } != nil,
              "a chat site's tab dropped on the chats joins")
        check(state.moveSidebarRows(row(joiner), to: .essential(before: nil)) && !joiner.inChats && joiner.pinned, "a chat dropped on Essentials leaves the section")
        let outline = state.sidebarOutline
        for (target, expected) in [
            (SidebarOutline.Target.before("essentials"), ChatsPosition.top), (.before("divider"), .aboveTabs), (.end, .bottom),
            (.before("tab:" + tail.id), .bottom), (.before("tab:" + anchor.id), .belowEssentials),
        ] {
            let moving = state.sidebarRows(chats: true)
            check(outline.chatsPosition(for: moving, at: target) == expected, "a drag of the section over \(target) lands \(expected) (\(String(describing: outline.chatsPosition(for: moving, at: target))))")
        }
        check(!state.acceptsSidebarRows(state.sidebarRows(chats: true), at: .chat(before: nil)) && !state.acceptsSidebarRows(state.sidebarRows(chats: true), at: .essential(before: nil)),
              "the section can't be dropped on its own chats or on Essentials")
        check(state.moveSidebarRows(state.sidebarRows(chats: true), to: .before("divider")) && state.chatsPosition == .aboveTabs, "dropping the section before the New Tab line moves it there")
        let moved = state.sidebarOutline
        check(moved.place(for: state.sidebarRows(chats: true), at: .before("tab:" + tail.id)) == moved.chatsPlace(.bottom), "the gap shows where the section will really go")
        state.setChatsPosition(.belowEssentials)
        let before = state.tabs.map(\.id)
        state.apply(state.sidebarOutline)
        check(state.tabs.map(\.id).filter { id in state.tab(id)?.inChats != true } == before.filter { id in state.tab(id)?.inChats != true }
              && state.chatTabs.allSatisfy { $0.pinned }, "writing the outline back leaves the chats alone")

        // The drop spots.
        let tabs = state.chatTabs
        let pitch = ChatsLayout.row + ChatsLayout.gap
        func spot(row: Int, lower: Bool) -> ChatsLayout.Spot {
            ChatsLayout.spot(inRow: CGPoint(x: 60, y: ChatsLayout.header + CGFloat(row) * pitch + (lower ? 26 : 8)), state: state)
        }
        check(tabs.count >= 3 && spot(row: 1, lower: false) == .chats(before: tabs[1].id), "the upper half of a chat is before it")
        check(spot(row: 1, lower: true) == .chats(before: tabs[2].id), "the lower half of a chat is after it")
        check(ChatsLayout.spot(inRow: CGPoint(x: 40, y: 10), state: state) == .header, "over the header is the header")
        check(ChatsLayout.spot(inRow: CGPoint(x: 40, y: ChatsLayout.height(state) - 2), state: state) == .after, "under the chats is below them")

        // The real list.
        await settle()
        if let rig = OutlineDragRig(browser) {
            let grabbed = await rig.fromRunLoop { rig.node(SidebarOutline.Row.chatsID) != nil }
            check(grabbed, "the full sidebar's list has the section's row")
            let target = rig.row("divider")
            if grabbed, target >= 0 {
                let drag = PretendDrag(chats: true, window: rig.window)
                let took = await rig.drop(drag, at: rig.point(row: target, fraction: 0.3))
                await settle(500)
                check(took && state.chatsPosition == .aboveTabs, "dragging the header over the New Tab line moves the section there (\(state.chatsPosition))")
                check(rig.problems().isEmpty, "the list shows what the model says after it (\(rig.problems()))")
                state.setChatsPosition(.belowEssentials)
                await settle(500)
            }
            if let chats = rig.node(SidebarOutline.Row.chatsID) {
                let rect = rig.outlineView.rect(ofRow: rig.outlineView.row(forItem: chats))
                let drag = PretendDrag(tab: state.chatTabs[4].id, window: rig.window)
                let at = rig.outlineView.convert(NSPoint(x: rect.minX + 60, y: rect.minY + ChatsLayout.header + 8), to: nil)
                let took = await rig.drop(drag, at: at)
                await settle(400)
                check(took && state.chatTabs.first?.id == tabs[4].id, "dropping a chat on the first chat of the list's section puts it first")
            }
        } else {
            check(false, "the full sidebar's list is on screen")
        }

        await layouts(browser, state, check: check, settle: settle)
        await news(browser, state, check: check, settle: settle)
    }

    // MARK: Demo

    /// For windowshots: `chatsdemo:<layout>[,<position>][,folded][,hidden]` with layout `full`, `rail` or `top`, and position
    /// `top`, `below` (the default), `above` or `bottom`; `real` fetches the sites' own icons, `card` puts the section on its card. The first call seeds a Space with Essentials, pinned and loose tabs
    /// and eight sleeping chats, two with news.
    static func demo(_ browser: BrowserWindowController, _ arg: String) {
        let state = browser.state
        if state.chatTabs.isEmpty {
            let home = state.newTab(url: "https://docs.invalid/")!
            home.title = "Project notes"
            for (index, name) in ["Mail", "Calendar", "Maps", "Music"].enumerated() {
                let tab = state.newTab(url: "https://\(name.lowercased()).invalid/", select: false)!
                tab.title = name
                state.movePin(tab.id, intoGrid: index > 0)
            }
            for name in ["Reading list", "Design review", "Trip planning"] { state.newTab(url: "https://\(name.split(separator: " ")[0].lowercased()).invalid/", select: false)?.title = name }
            let titles = ["ChatGPT", "Claude", "Gemini", "Perplexity", "Copilot", "Le Chat", "Ikago Assistant", "ChatGPT: Travel"]
            for (index, url) in (Array(sites.prefix(7)) + ["https://chatgpt.com/c/8"]).enumerated() {
                let tab = state.newTab(url: url, select: false)!
                tab.title = titles[index]
                tab.isHibernating = true
                tab.lastUsed = Date().addingTimeInterval(-Double(index) * (index < 4 ? 1_500 : 70_000))
                // `real`: the site's own icon, fetched, for screenshots that should look like the real thing.
                tab.faviconURL = URL(string: arg.contains("real") ? "https://\(AddressResolver.hostname(url))/favicon.ico" : "http://127.0.0.1:9/chat.ico")
                state.addToChats(tab.id)
            }
            state.updateTitle(tabID: state.chatTabs[0].id, title: "(3) ChatGPT")
            state.updateTitle(tabID: state.chatTabs[2].id, title: "* Gemini")
            state.select(home.id)
        }
        let parts = arg.split(separator: ",").map(String.init)
        switch parts.first {
        case "rail": rail(state)
        case "top": top(state, essentials: parts.contains("tabrow") == false)
        default: full(state)
        }
        state.setChatsPosition(["top": .top, "above": .aboveTabs, "bottom": .bottom][parts.dropFirst().first { ["top", "above", "bottom", "below"].contains($0) } ?? ""] ?? .belowEssentials)
        state.setChatsCollapsed(parts.contains("folded"))
        state.setChatsHidden(parts.contains("hidden"))
        state.setChatsOnCard(parts.contains("card"))
    }

    // MARK: Layouts

    private static func full(_ state: BrowserState) {
        LayoutSwitch.set(tabs: false, state: state)
        state.browserPreferences.sidebarCompact = nil
        state.browserPreferences.showPinnedGrid = nil
        state.sidebarVisible = true
    }

    private static func rail(_ state: BrowserState) {
        full(state)
        state.browserPreferences.sidebarCompact = true
    }

    /// Top Tabs with Essentials on (the icon sidebar has the pins, and the chats), or off (the tab row has both).
    private static func top(_ state: BrowserState, essentials: Bool) {
        LayoutSwitch.set(tabs: true, state: state)
        state.browserPreferences.sidebarCompact = nil
        state.browserPreferences.showPinnedGrid = essentials ? nil : false
        state.sidebarVisible = true
    }

    private static func layouts(_ browser: BrowserWindowController, _ state: BrowserState,
                                check: (Bool, String) -> Void, settle: (Int) async -> Void) async {
        let chats = state.chatTabs
        state.setChatsCollapsed(false); state.setChatsHidden(false); state.setChatsPosition(.belowEssentials)

        // The full sidebar: the header, then a row per chat at the list's row height, in order, none over another.
        full(state)
        await settle(900)
        let section = LayoutChecks.frames["sidebar-chats"]
        let rows = chats.compactMap { LayoutChecks.isPresent("chat-row-\($0.id)") ? LayoutChecks.frames["chat-row-\($0.id)"] : nil }
        check(LayoutChecks.isPresent("sidebar-chats") && rows.count == chats.count, "the full sidebar draws the section and a row for each of \(chats.count) chats")
        if let section {
            check(rows.allSatisfy { $0.minX >= section.minX - 0.5 && $0.maxX <= section.maxX + 0.5 && abs($0.height - ChatsLayout.row) < 0.5 },
                  "every chat is a full row of the section at the list's row height")
            check(abs(section.height + ChatsLayout.foot - ChatsLayout.height(state)) < 1.5, "the section is as tall as the list gave it (\(section.height) of \(ChatsLayout.height(state)))")
            check(zip(rows, rows.dropFirst()).allSatisfy { $1.minY >= $0.maxY - 0.5 }, "the chats are in order, one under another")
        }
        check(LayoutChecks.isPresent("chats-new-chat"), "the header has New Chat")
        state.setChatsOnCard(true)
        await settle(700)
        if let card = LayoutChecks.frames["sidebar-chats"], let first = LayoutChecks.frames["chat-row-\(chats[0].id)"] {
            check(abs(card.height + ChatsLayout.foot - ChatsLayout.height(state)) < 1.5 && first.minX >= card.minX + ChatsLayout.cardPad - 0.5,
                  "on its card the section is as tall as the list gave it, its chats inside the card's edges")
        } else {
            check(false, "on its card the section and its chats are on screen")
        }
        state.setChatsOnCard(false)
        await settle(500)
        check(LayoutChecks.cutRows.isEmpty, "no list row is cut \(LayoutChecks.cutRows.values.sorted())")
        check(LayoutChecks.isPresent("sidebar-chats-header"), "the header is on screen")
        state.setChatsCollapsed(true)
        await settle(700)
        check(!LayoutChecks.isPresent("chat-row-\(chats[0].id)") && abs((LayoutChecks.frames["sidebar-chats"]?.height ?? 0) - ChatsLayout.header) < 1.5,
              "folded, only the header is left")
        state.setChatsCollapsed(false)
        state.setChatsHidden(true)
        await settle(700)
        check(LayoutChecks.isPresent("show-hidden-chats") && !LayoutChecks.isPresent("sidebar-chats"), "hidden, the full sidebar leaves the line that shows it again")
        state.setChatsHidden(false)

        // The icon sidebar: a column of tiles in the rail's width.
        rail(state)
        await settle(900)
        let railTiles = chats.compactMap { LayoutChecks.isPresent("rail-tab-\($0.id)") ? LayoutChecks.frames["rail-tab-\($0.id)"] : nil }
        check(railTiles.count == chats.count, "the icon sidebar draws a tile for each chat")
        if let column = LayoutChecks.frames["rail-chats"] {
            check(railTiles.allSatisfy { $0.minX >= column.minX - 1 && $0.maxX <= column.maxX + 1 && $0.maxX <= BrowserState.sidebarRailWidth + 1 && abs($0.width - 36) < 1 && $0.minY >= column.minY - 0.5 && $0.maxY <= column.maxY + 0.5 },
                  "the tiles are inside the column and the rail's width")
            check(abs(column.height - (ChatsLayout.railHeight(state) - 4)) < 6, "the column is as tall as the list gave it (\(column.height) of \(ChatsLayout.railHeight(state)))")
        } else {
            check(false, "the icon sidebar's column is on screen")
        }
        check(LayoutChecks.isPresent("rail-chats-header"), "the icon sidebar has its header tile")
        check(LayoutChecks.cutRows.isEmpty, "no icon sidebar row is cut \(LayoutChecks.cutRows.values.sorted())")
        state.setChatsHidden(true)
        await settle(700)
        check(LayoutChecks.isPresent("show-hidden-chats") && !LayoutChecks.isPresent("rail-chats"), "hidden, the icon sidebar leaves the line that shows it again")
        state.setChatsHidden(false)
        state.setChatsCollapsed(true)
        await settle(700)
        check(LayoutChecks.isPresent("rail-chats-header") && !LayoutChecks.isPresent("rail-tab-\(chats[0].id)"), "folded, the icon sidebar has the header alone")
        state.setChatsCollapsed(false)

        // Top Tabs with Essentials: the icon sidebar has the chats.
        top(state, essentials: true)
        await settle(900)
        check(!state.chatsInTabRow && LayoutChecks.isPresent("rail-chats") && !LayoutChecks.isPresent("top-chats-chip"), "Top Tabs with Essentials keeps the chats in the icon sidebar")
        // Top Tabs without: the tab row has them after the pins.
        top(state, essentials: false)
        await settle(900)
        check(state.chatsInTabRow && LayoutChecks.isPresent("top-chats-chip") && !LayoutChecks.isPresent("rail-chats"), "Top Tabs without Essentials leads the row with the chats")
        let strip = LayoutChecks.frames["sidebar-top-tabs"]
        let rowTiles = chats.compactMap { LayoutChecks.isPresent("top-tab-\($0.id)") ? LayoutChecks.frames["top-tab-\($0.id)"] : nil }
        check(rowTiles.count == chats.count && rowTiles.allSatisfy { abs($0.width - SidebarTopTabs.pinnedWidth) < 1 }, "the row has a tab for each chat at the pinned tabs' width")
        check(rowTiles.enumerated().allSatisfy { index, a in rowTiles.dropFirst(index + 1).allSatisfy { !a.intersects($0) } }, "the row's chats don't overlap")
        check(strip.map { strip in LayoutChecks.frames["top-chats-chip"].map { $0.minX >= strip.minX - 1 } == true } == true, "the chip leads the chats")
        state.setChatsCollapsed(true)
        await settle(700)
        check(LayoutChecks.isPresent("top-chats-chip") && !LayoutChecks.isPresent("top-tab-\(chats[0].id)"), "folded, the row has the chip alone")
        state.setChatsCollapsed(false)
        state.setChatsHidden(true)
        await settle(700)
        check(LayoutChecks.isPresent("top-chats-chip") && !LayoutChecks.isPresent("top-tab-\(chats[0].id)"), "hidden, the row's chip is still there to show them")
        state.setChatsHidden(false)
        full(state)
        await settle(900)
    }

    // MARK: News

    private static func news(_ browser: BrowserWindowController, _ state: BrowserState,
                             check: (Bool, String) -> Void, settle: (Int) async -> Void) async {
        let chats = state.chatTabs
        guard chats.count > 2, let home = state.tabs.first(where: { $0.url == "about:blank#chats-home" }) else { return check(false, "chats to give news") }
        state.select(home.id)
        state.updateTitle(tabID: chats[0].id, title: "(3) ChatGPT")
        state.updateTitle(tabID: chats[1].id, title: "(2) Claude")
        check(chats[0].attention == .count(3) && state.chatsAttention == .count(5), "two chats with news add up to 5 (\(state.chatsAttention))")
        full(state)
        await settle(800)
        check(LayoutChecks.isPresent("attention-list-\(chats[0].id)") && LayoutChecks.frames["attention-list-\(chats[0].id)"].map { badge in
            LayoutChecks.frames["chat-row-\(chats[0].id)"].map { badge.maxX <= $0.maxX && badge.minX > $0.midX && abs(badge.midY - $0.midY) < 2 } == true } == true,
              "the full sidebar shows the badge at the end of the chat's row")
        check(!LayoutChecks.isPresent("attention-list-\(chats[3].id)"), "a chat without news has no badge")
        check(!LayoutChecks.isPresent("attention-chats-header"), "open, the header shows no total")
        state.setChatsCollapsed(true)
        await settle(700)
        check(LayoutChecks.isPresent("attention-chats-header"), "folded, the header carries the total")
        state.setChatsCollapsed(false)
        rail(state)
        await settle(900)
        check(LayoutChecks.isPresent("attention-rail-\(chats[0].id)"), "the icon sidebar shows the badge on the tile")
        state.setChatsCollapsed(true)
        await settle(700)
        check(LayoutChecks.isPresent("attention-chats-header"), "folded, the icon sidebar's header carries the total")
        state.setChatsCollapsed(false)
        top(state, essentials: false)
        await settle(900)
        check(LayoutChecks.isPresent("attention-top-\(chats[0].id)"), "Top Tabs shows the badge on the chat's tab")
        state.setChatsCollapsed(true)
        await settle(700)
        check(LayoutChecks.isPresent("attention-chats-header"), "folded, Top Tabs' chip carries the total")
        state.setChatsCollapsed(false)
        state.updateTitle(tabID: chats[0].id, title: "ChatGPT")
        state.updateTitle(tabID: chats[1].id, title: "Claude")
        check(state.chatsAttention == .none, "no news, no total")
        full(state)
        await settle(500)
    }
}
#endif
