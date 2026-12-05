#if DEBUG
import Foundation

/// Tab groups in the Top Tabs row (`TopRowEntry`), where groups show (`GroupPlacement`), and hiding a group.
@MainActor
enum TopBarGroupChecks {
    static func run() {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST topbargroups \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let root = FileManager.default.temporaryDirectory.appending(path: "IkagoTopBarGroups-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let state = BrowserState(store: SessionStore(directory: root))
        state.browserPreferences.sidebarTopTabs = true
        let work = state.createFolder(named: "Work"), inner = state.createFolder(named: "Inner", parentID: work.id)
        let a = state.newTab(url: "https://example.com/a", select: false, folderID: work.id)!
        let b = state.newTab(url: "https://example.com/b", select: false, folderID: inner.id)!
        let loose = state.newTab(url: "https://example.com/loose")!
        func row() -> [String] {
            var seen = Set<String>()
            return TopRowEntry.row(state: state, seen: &seen).map(\.id)
        }
        check(row() == ["chip:" + work.id, a.id, b.id, loose.id] || row() == ["chip:" + work.id, b.id, a.id, loose.id],
              "a chip leads its group's tabs, nested groups included, then the ungrouped tabs")
        state.toggleFolder(work.id)
        check(row() == ["chip:" + work.id, loose.id], "a collapsed group shows its chip only")
        state.select(a.id)
        check(row() == ["chip:" + work.id, a.id, loose.id], "the active tab stays beside its collapsed group's chip")
        state.toggleFolder(work.id)

        state.browserPreferences.groupPlacement = .sidebar
        check(!state.showsGroupsInTopBar && state.showsGroupsInSidebar && row() == [loose.id], "Sidebar keeps groups out of the tab row")
        state.browserPreferences.groupPlacement = .topBar
        check(state.showsGroupsInTopBar && !state.showsGroupsInSidebar, "Tab Row keeps groups out of the icon sidebar")
        state.browserPreferences.groupPlacement = nil
        check(state.showsGroupsInTopBar && !state.showsGroupsInSidebar, "the tab row by default")
        let both = try? JSONDecoder().decode(GroupPlacement.self, from: Data("\"both\"".utf8))
        check(both == .topBar, "a saved Both reads as the tab row")

        // Hiding: saved, asleep, out of the row; selecting a tab of it shows it again.
        state.select(b.id)
        state.hideFolder(work.id)
        check(state.folders.first { $0.id == work.id }?.isClosed == true && a.isHibernating && b.isHibernating, "a hidden group's pages unload")
        check(state.activeTabID == loose.id, "the selection leaves a hidden group")
        check(row() == [loose.id] && state.closedFolders.map(\.id) == [work.id], "a hidden group leaves the tab row and is listed as hidden")
        check(state.tab(a.id) != nil && state.folders.contains { $0.id == inner.id }, "its tabs and inner groups stay saved")
        state.select(b.id)
        check(state.folders.first { $0.id == work.id }?.isClosed == nil, "selecting a tab inside a hidden group shows the group again")
        state.hideFolder(work.id)
        state.reopenFolder(work.id)
        check(state.folders.first { $0.id == work.id }?.isClosed == nil && state.activeTabID.map { [a.id, b.id].contains($0) } == true,
              "showing a group selects one of its tabs")
        check(state.folders.first { $0.id == work.id }?.isOpen == true && row().contains(a.id) && row().contains(b.id),
              "showing a group opens it, so the whole group is in the row, not only the selected tab")
        // Top Bar options: where pins sit, the edge peek, and the address bar's styles.
        state.sidebarVisible = true
        check(!state.pinsInTabRow, "with the icon sidebar shown, pins sit in it")
        state.browserPreferences.showPinnedGrid = false
        check(state.pinsInTabRow, "with the pinned grid off, pins lead the tab row")
        state.browserPreferences.showPinnedGrid = nil
        state.sidebarVisible = false
        check(!state.pinsInTabRow, "with the sidebar hidden but sliding in at the edge, pins stay in it")
        check(state.sidebarEdgePeek, "the hidden sidebar reveals at the edge by default")
        state.browserPreferences.sidebarEdgePeek = false
        check(!state.sidebarEdgePeek, "the edge reveal can be turned off")
        check(state.pinsInTabRow, "with the sidebar hidden and no edge reveal, pins lead the tab row")
        check(state.tabsAddressStyle == .wide, "the address bar is full width by default")
        func legacyAddressPreferences() throws -> BrowserPreferences? {
            let defaults = try JSONEncoder().encode(BrowserPreferences())
            guard var fields = try JSONSerialization.jsonObject(with: defaults) as? [String: Any] else { return nil }
            fields["pageBarStyle"] = "fade"
            fields["tabsAddressStyle"] = "title"
            fields["tabsSoftEdge"] = true
            let saved = try JSONSerialization.data(withJSONObject: fields)
            return try JSONDecoder().decode(BrowserPreferences.self, from: saved)
        }
        let recoveredAddress = try? legacyAddressPreferences()
        check(recoveredAddress?.pageBarStyle == .wide && recoveredAddress?.tabsAddressStyle == .title,
              "a retired Soft Edge style restores as Address Field and leaves Site and Title selected")
        let address = TabItem(url: "https://www.example.com/docs/a%20b?x=1")
        check(address.shortAddress == "example.com/docs/a b?x=1", "Full Width shows the address without scheme or www")
        check(TabItem(url: "https://example.com/").shortAddress == "example.com", "a lone trailing slash is dropped")

        // Where groups sit in the row (`TabRowGroupOrder`), and moving a group as one piece among the tabs.
        let order = BrowserState(store: SessionStore(directory: root.appending(path: "order")))
        order.browserPreferences.sidebarTopTabs = true
        let first = order.createFolder(named: "First")
        let a1 = order.newTab(url: "https://example.com/a1", select: false, folderID: first.id)!
        let l1 = order.newTab(url: "https://example.com/l1", select: false)!
        let l2 = order.newTab(url: "https://example.com/l2", select: false)!
        let l3 = order.newTab(url: "https://example.com/l3", select: false)!
        let second = order.createFolder(named: "Second", with: l2.id)
        func rowIDs() -> [String] {
            var seen = Set<String>()
            return TopRowEntry.row(state: order, seen: &seen).map(\.id)
        }
        let chip1 = "chip:" + first.id, chip2 = "chip:" + second.id
        check(order.tabRowGroupOrder == .anywhere && order.groupsMoveAmongTabs, "groups sit among the tabs by default")
        check(rowIDs() == [chip1, a1.id, l1.id, chip2, l2.id, l3.id], "anywhere: the first group leads, a group made from a tab keeps its place")
        order.browserPreferences.tabRowGroups = .start
        check(rowIDs() == [chip1, a1.id, chip2, l2.id, l1.id, l3.id] && !order.groupsMoveAmongTabs, "start: every group, with its tabs, leads the row")
        order.browserPreferences.tabRowGroups = .end
        check(rowIDs() == [l1.id, l3.id, chip1, a1.id, chip2, l2.id], "end: every group, with its tabs, closes the row")
        order.placeFolder(second.id, relativeTo: first.id, after: false)
        check(rowIDs() == [l1.id, l3.id, chip2, l2.id, chip1, a1.id], "end: groups reorder among themselves")
        order.browserPreferences.tabRowGroups = nil
        check(rowIDs() == [chip2, l2.id, chip1, a1.id, l1.id, l3.id], "anywhere again: a group placed before another joins the block")
        order.placeFolderAmongTabs(first.id, relativeTo: l1.id, after: true)
        check(rowIDs() == [chip2, l2.id, l1.id, chip1, a1.id, l3.id], "a group dropped after a tab sits between it and the next, with its tabs")
        order.placeFolderAtEnd(second.id)
        check(rowIDs() == [l1.id, chip1, a1.id, l3.id, chip2, l2.id], "a group dropped past the last tab closes the row")
        order.placeFolderAmongTabs(first.id, relativeTo: l1.id, after: false)
        check(rowIDs() == [chip1, a1.id, l1.id, l3.id, chip2, l2.id], "a group dropped before the first tab leads the row")
        let nested = order.createFolder(named: "Nested", parentID: second.id)
        check(order.rootFolder(of: nested.id)?.id == second.id && order.rootFolder(of: second.id)?.id == second.id, "a nested group's chip is its top-level group's")
        check(!order.canPlaceFolder(second.id, relativeTo: nested.id) && order.canPlaceFolder(first.id, relativeTo: second.id), "a group never goes beside its own group")
        order.browserPreferences.tabRowGroups = .end
        let saved = try? JSONEncoder().encode(order.browserPreferences)
        check(saved.flatMap { try? JSONDecoder().decode(BrowserPreferences.self, from: $0) }?.tabRowGroups == .end, "the order is saved with the preferences")
        check((try? JSONDecoder().decode(TabRowGroupOrder.self, from: Data("\"sideways\"".utf8))) == .anywhere, "an unknown saved order reads as anywhere")
        check((try? JSONDecoder().decode(BrowserPreferences.self, from: Data("{}".utf8)))?.tabRowGroups == nil, "a profile without the order keeps groups where they were")
        print("IKTEST topbargroupchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
