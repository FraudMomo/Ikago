#if DEBUG
import Foundation

/// Saved toolbar layouts from before the current places read into the place nearest each old one, once, and the new places
/// round-trip.
@MainActor
enum ChromeLayoutChecks {
    static func run() {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST chromelayout \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        func decode(_ json: String) -> ChromeLayout? { try? JSONDecoder().decode(ChromeLayout.self, from: Data(json.utf8)) }

        let old = decode("""
        {"topLeading":["history"],"topCenter":["bookmarks"],"sidebarTop":["back","forward"],
         "bottomLeading":["settings"],"sidebarBottom":["spaces"],"bottomTrailing":["downloads"],
         "toolbarLeading":["back"],"toolbarNearLeading":["reload"],"toolbarNearTrailing":["share"],"toolbarTrailing":["notes"],
         "pageBarLeading":["forward"],"pageBarTrailing":["devices"],"addressShowsReload":false,"addressShowsSiteInfo":true,
         "rail":["sidebarToggle"],"sidebarShowsAddress":true,"sidebarShowsNewTab":false}
        """)
        check(old?.sidebarTop == [.history, .bookmarks, .back, .forward], "a top row's left, centre and right join in order")
        check(old?.sidebarBottom == [.settings, .spaces, .downloads], "a bottom row's left, centre and right join in order")
        check(old?.toolbarLeading == [.back, .reload] && old?.toolbarTrailing == [.share, .notes],
              "the places beside the address join the toolbar's sides")
        check(old?.address == [.siteInfo, .forward, .devices], "the bar above the page and the address switches move into the address field")
        check(old?.sidebarShowsNewTab == false && old?.rail == [.sidebarToggle], "the rest stays")
        check(decode("{}") == ChromeLayout(), "an empty layout is the default")
        check(old?.sidebarTopLeading == [] && old?.abovePageLeading == [] && old?.abovePageTrailing == []
              && old?.railTop == [], "the old bar above the page never fills the places beside the address")
        // A layout saved before the tab row had places keeps every control where it was; the row's places start empty.
        let saved = decode(#"{"toolbarLeading":["back","forward"],"toolbarTrailing":["tabGroups","share"],"rail":["history"]}"#)
        check(saved?.toolbarLeading == [.back, .forward] && saved?.toolbarTrailing == [.tabGroups, .share] && saved?.rail == [.history]
              && saved?.tabRowLeading == [] && saved?.tabRowTrailing == [], "a saved Top Tabs layout keeps its controls; the tab row's places start empty")
        var row = saved ?? ChromeLayout()
        row.place(.tabGroups, in: .tabRowTrailing)
        check(row.tabRowTrailing == [.tabGroups] && row.toolbarTrailing == [.share], "a control moved to the tab row leaves the toolbar")
        var placed = old ?? ChromeLayout()
        placed.place(.history, in: .sidebarTopLeading)
        placed.place(.settings, in: .abovePageTrailing)
        placed.place(.notes, in: .railTop)
        placed.place(.sidebarToggle, in: .railTop)
        check(placed.sidebarTopLeading == [.history] && !placed.sidebarTop.contains(.history),
              "beside the traffic lights shares the sidebar rows' items")
        check(placed.abovePageTrailing == [.settings] && placed.sidebarBottom.contains(.settings),
              "beside the address above the page is a place of its own")
        check(placed.railTop == [.notes, .sidebarToggle] && placed.rail.isEmpty, "the rail's top and foot share their items")
        if let data = try? JSONEncoder().encode(placed) {
            check(decode(String(decoding: data, as: UTF8.self)) == placed, "the four new places read back as saved")
        } else {
            check(false, "the four new places read back as saved")
        }
        if let old, let data = try? JSONEncoder().encode(old) {
            check(decode(String(decoding: data, as: UTF8.self)) == old, "the new places read back as saved")
        } else {
            check(false, "the new places read back as saved")
        }
        print("IKTEST chromelayoutchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
