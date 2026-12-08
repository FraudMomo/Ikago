#if DEBUG
import AppKit

/// New Tab in Group: the tab opens at the end of that group (opened first if shut) and is the one in front, and live
/// folders and the Agents group have no plus.
@MainActor
enum GroupNewTabChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST groupnewtab \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let state = browser.state
        let folder = state.createFolder(named: "Plus check", parentID: nil)
        _ = state.newTab(url: "about:blank", folderID: folder.id)
        if state.folders.first(where: { $0.id == folder.id })?.isOpen == true { state.toggleFolder(folder.id) }
        let before = state.tabs(in: folder).count
        browser.newTab(inGroup: folder.id)
        let members = state.tabs(in: folder)
        check(members.count == before + 1 && members.last?.id == state.activeTabID, "the new tab is the group's last and in front")
        check(state.folders.first(where: { $0.id == folder.id })?.isOpen == true, "a shut group opens for it")
        check(GroupNewTabButton.applies(to: folder), "a plain group has the plus")
        var live = folder; live.live = LiveSource(kind: .feed, target: "https://example.com/feed")
        var agents = folder; agents.role = .agents
        check(!GroupNewTabButton.applies(to: live) && !GroupNewTabButton.applies(to: agents), "live folders and the Agents group don't")
        browser.dismissCommandPalette()

        // A press on the sidebar's plus reaches it, rather than the outline's open-and-shut.
        if !state.usesTabsLayout, let window = browser.window, let root = window.contentView {
            AgentsHideProbe.shared.isGroupPlusForced = true
            defer { AgentsHideProbe.shared.isGroupPlusForced = false }
            try? await Task.sleep(for: .milliseconds(600))
            let count = state.tabs(in: folder).count
            if let frame = LayoutChecks.frames["sidebar-folder-\(folder.id)"], let span = OutlineGroupHeader.plusSpan(of: folder.id, state: state) {
                let top = NSPoint(x: frame.maxX - (span.lowerBound + span.upperBound) / 2, y: frame.midY)
                let point = root.convert(NSPoint(x: top.x, y: root.isFlipped ? top.y : root.bounds.height - top.y), to: nil)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1) {
                        window.sendEvent(event)
                    }
                }
                try? await Task.sleep(for: .milliseconds(600))
                check(state.tabs(in: folder).count == count + 1 && state.folders.first(where: { $0.id == folder.id })?.isOpen == true,
                      "clicking the header's plus opens a tab in the group, and the group stays open")
                browser.dismissCommandPalette()
            } else { check(false, "the group's header is in the sidebar") }
        }
        for tab in state.tabs(in: folder) { state.closeTab(tab.id) }
        state.deleteFolder(folder.id)
        print("IKTEST groupnewtabchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
