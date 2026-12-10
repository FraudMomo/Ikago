#if DEBUG
import AppKit
import LocalAuthentication
import IOBluetooth
import SwiftUI
import WebKit

/// Debug-only scripted driver for unattended smoke tests. Active only with
/// IKAGO_TEST_MODE=1 (in-memory website data, temporary session) and IKAGO_TEST_ACTIONS, e.g.
///   "wait:4;dump;close;wait:1;dump;reopen;split;pin;layout:horizontal;mode:dark;dump;quit"
/// Actions go through the same command paths as menus/shortcuts; `dump` prints one
/// `IKTEST {json}` line with model + live page state.
@MainActor
enum TestDriver {
    static func runIfRequested(controller: BrowserWindowController) {
        let env = ProcessInfo.processInfo.environment
        guard env["IKAGO_TEST_MODE"] != nil, let script = env["IKAGO_TEST_ACTIONS"] else { return }
        setvbuf(stdout, nil, _IOLBF, 0)  // keep output if the process dies
        // Only a normal quit runs exit handlers: no line here after an early end means the process was killed.
        atexit { fputs("IKTEST exit\n", stdout); fflush(stdout) }
        print("IKTEST pid \(getpid())")  // so the crash explorer only takes reports from its own launch
        TestPromptWatchdog.start()
        // Why a walk ended: every window that closes, and what is left open afterwards.
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                let left = NSApp.windows.filter { $0 !== window && $0.isVisible }.map { "\(type(of: $0))" }
                print("IKTEST windowclose \(window.map { "\(type(of: $0)) main=\($0.canBecomeMain) visible=\($0.isVisible) attached=\($0.parent != nil)" } ?? "?") left=\(left)")
            }
        }
        let actions = script.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        Task { @MainActor in
            for action in actions { await perform(action, controller) }
        }
    }

    private static func perform(_ action: String, _ c: BrowserWindowController) async {
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        let arg = parts.count > 1 ? parts[1] : ""
        let state = c.state
        print("IKTEST action \(action)")
        switch parts[0] {
        case "mainlatency":  // <seconds>: how long the main thread takes to answer, every 20 ms, worst per half second
            let seconds = Double(arg) ?? 8
            let worst = await withCheckedContinuation { (done: CheckedContinuation<[Double], Never>) in
                Thread.detachNewThread {
                    let start = Date()
                    var buckets = [Double](repeating: 0, count: Int(seconds * 2) + 1)
                    while Date().timeIntervalSince(start) < seconds {
                        let sent = Date(), answered = DispatchSemaphore(value: 0)
                        DispatchQueue.main.async { answered.signal() }
                        answered.wait()
                        let bucket = min(buckets.count - 1, Int(sent.timeIntervalSince(start) * 2))
                        buckets[bucket] = max(buckets[bucket], Date().timeIntervalSince(sent) * 1000)
                        Thread.sleep(forTimeInterval: 0.02)
                    }
                    done.resume(returning: buckets)
                }
            }
            print("IKTEST mainlatency ms " + worst.map { String(Int($0)) }.joined(separator: " "))
        case "eventlog":  // <seconds>: the pointer events the app receives (moves, enters, exits), and its activation
            print("IKTEST eventlog active=\(NSApp.isActive) key=\(c.window?.isKeyWindow == true) main=\(c.window?.isMainWindow == true)")
            var moves = 0, last = Date.distantPast
            let monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate]) { event in
                MainActor.assumeIsolated {
                    if event.type == .mouseMoved { moves += 1; if Date().timeIntervalSince(last) < 0.5 { return } ; last = Date() }
                    print("IKTEST eventlog \(event.type.rawValue) window=\(event.window.map { "\(type(of: $0))" } ?? "nil") moves=\(moves) active=\(NSApp.isActive) key=\(c.window?.isKeyWindow == true)")
                }
                return event
            }
            try? await Task.sleep(for: .seconds(Double(arg) ?? 10))
            if let monitor { NSEvent.removeMonitor(monitor) }
            print("IKTEST eventlog end moves=\(moves) active=\(NSApp.isActive) key=\(c.window?.isKeyWindow == true) windows=\(NSApp.orderedWindows.map { "\(type(of: $0))@\($0.level.rawValue)/\($0.ignoresMouseEvents)" })")
        case "wait": try? await Task.sleep(for: .seconds(Double(arg) ?? 1))
        case "savecard": DemoSetup.saveCard(arg, c)  // strong | nousername | update | regular | off
        case "autofillcard": DemoSetup.autofillCard(arg, c)  // address | card | off
        case "agentstate": DemoSetup.agent(arg, c)  // working | paused | approval | allowsite | stop
        case "agentrestafter": AgentActivity.restAfter = .milliseconds(Int(arg) ?? 20_000)  // <ms>: how soon a quiet agent rests (idle Agents group)
        case "agentend": for id in Array(AgentActivity.shared.tabs.keys) { AgentActivity.shared.end(id) }  // every driven tab's action ends: an agent between requests
        case "agentsdemo": DemoSetup.agentTabs(arg, c)  // <tabs>[,<agent>[,<fixture port>]]: tabs of an agent in the Agents group
        case "demo": await DemoSetup.run(c, arg: arg)  // <port>[,chromium]: sample data and the demo site (scripts/demo.sh)
        case "dragprobe":  // <seconds>: selects two tabs, prints screen points to drag the first below the fifth (a real drag
                           // needs posted mouse events from outside, e.g. a CGEvent script), then prints the order
            let s = c.state
            let made = (1...5).compactMap { s.newTab(url: "https://example.com/?drag\($0)") }
            try? await Task.sleep(for: .seconds(1.5))
            c.chrome.selectedTabIDs = [made[0].id, made[1].id]
            try? await Task.sleep(for: .milliseconds(500))
            func point(_ id: String) -> String {
                guard let f = LayoutChecks.frames["sidebar-tab-\(id)"], let w = c.window, let content = w.contentView else { return "none" }
                let p = w.convertPoint(toScreen: content.convert(NSPoint(x: f.midX, y: content.isFlipped ? f.midY : content.bounds.height - f.midY), to: nil))
                let h = NSScreen.screens[0].frame.height
                return "\(Int(p.x)),\(Int(h - p.y))"
            }
            NSApp.activate(ignoringOtherApps: true); c.window?.makeKeyAndOrderFront(nil)
            print("IKTEST dragfrom \(point(made[0].id)) dragto \(point(made[4].id)) order=\(s.regularTabs.map(\.url).joined(separator: " "))")
            fflush(stdout)
            try? await Task.sleep(for: .seconds(Double(arg) ?? 8))
            print("IKTEST dragafter order=\(s.regularTabs.map(\.url).joined(separator: " ")) selected=\(c.chrome.selectedTabIDs.count)")
        case "groupdragprobe":  // <seconds>: three groups; prints screen points to drag the last group's header onto the
                                // first one's top edge (before) and onto the middle one's centre (inside), for posted drags
            let s = c.state
            let groups = ["GA", "GB", "GC"].map { name in
                let folder = s.createFolder(named: name)
                _ = s.newTab(url: "https://example.com/?\(name)", select: false, folderID: folder.id)
                s.toggleFolder(folder.id)  // shut, so headers sit one under another
                return folder
            }
            try? await Task.sleep(for: .seconds(1.5))
            func point(_ id: String, dy: CGFloat) -> String {
                guard let f = LayoutChecks.frames["sidebar-folder-\(id)"], let w = c.window, let content = w.contentView else { return "none" }
                let y = f.minY + dy
                let p = w.convertPoint(toScreen: content.convert(NSPoint(x: f.midX, y: content.isFlipped ? y : content.bounds.height - y), to: nil))
                return "\(Int(p.x)),\(Int(NSScreen.screens[0].frame.height - p.y))"
            }
            NSApp.activate(ignoringOtherApps: true); c.window?.makeKeyAndOrderFront(nil)
            func describe() -> String {
                s.orderedSpaceFolders.map { f in f.name + (f.parentID.flatMap { p in s.folders.first { $0.id == p }?.name }.map { "<" + $0 } ?? "") }
                    .joined(separator: " ")
            }
            print("IKTEST groupdrag from \(point(groups[2].id, dy: 17)) before \(point(groups[0].id, dy: 4)) into \(point(groups[1].id, dy: 17)) order=\(describe())")
            fflush(stdout)
            var sawDrag = false
            for _ in 0..<Int((Double(arg) ?? 8) * 10) {
                try? await Task.sleep(for: .milliseconds(100))
                if c.chrome.draggingFolderID != nil { sawDrag = true }
            }
            print("IKTEST groupdragafter order=\(describe()) dragStarted=\(sawDrag) window=\(c.window?.frame ?? .zero)")
        case "newtabprobe":  // ⌘T, type an address and press Return in every layout and address style, fast and slow;
                             // prints whether the new tab exists, is selected, is in the Top Bar row, and shows its page
            let s = c.state
            s.newTabMode = .commandBar
            var n = 0
            for layout in ["tabs", "sidebar"] {
                LayoutSwitch.set(tabs: layout == "tabs", state: s)
                for style in [AddressStyle.integrated, .floating] {
                    s.addressStyle = style
                    try? await Task.sleep(for: .milliseconds(600))
                    for delay in [0, 30, 400] {
                        n += 1
                        let url = "https://example.com/?newtab\(n)"
                        let before = Set(s.tabs.map(\.id))
                        c.newTab()
                        if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                        c.palette.query = url
                        c.palette.commit()
                        try? await Task.sleep(for: .milliseconds(1500))
                        let added = s.tabs.filter { !before.contains($0.id) }
                        let target = s.tabs.first { $0.url.contains("newtab\(n)") }
                        let active = s.activeTab
                        let inRow = target.map { t in s.looseTabs.contains { $0.id == t.id } } ?? false
                        let shown = c.activeController?.tab.id == active?.id && c.activeController?.page != nil
                        print("IKTEST newtab layout=\(layout) style=\(style.rawValue) delay=\(delay) added=\(added.count) found=\(target != nil) selected=\(target?.id == active?.id) inRow=\(inRow) shown=\(shown) activeURL=\(active?.url ?? "nil") blanks=\(s.tabs.filter { $0.url == "about:blank" }.count)")
                        fflush(stdout)
                    }
                }
            }
        case "perfstats":
            // Shows the performance overlay and prints what it reads after a few seconds.
            c.togglePerformanceStats(nil)
            try? await Task.sleep(for: .seconds(Double(arg) ?? 3))
            func labels(_ view: NSView) -> [String] { ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap(labels) }
            let overlay = c.window?.contentView?.subviews.first { $0 is PerformanceOverlay }
            print("IKTEST perfstats pid=\(getpid()) frame=\(overlay?.frame ?? .zero) text=\(overlay.map(labels) ?? [])")
        case "new": state.newTab(url: arg)
        case "tabs":  // <count>[,<url>]: opens that many background tabs (the url gets ?n=<index>)
            let parts = arg.split(separator: ",", maxSplits: 1).map(String.init)
            let url = parts.count > 1 ? parts[1] : "about:blank"
            for index in 0..<(Int(parts.first ?? "") ?? 50) {
                _ = state.newTab(url: url == "about:blank" ? url : "\(url)?n=\(index)", select: false)
            }
            print("IKTEST tabs count=\(state.tabs.count)")
        case "importtabs":  // <count>[,<url>]: runs Ikago's own import merge with that many tabs (some pinned, most in
            // groups, like another browser's window), plus bookmarks and history, into the current Space; nothing is read from disk
            let parts = arg.split(separator: ",", maxSplits: 1).map(String.init)
            let count = Int(parts.first ?? "") ?? 100, base = parts.count > 1 ? parts[1] : "https://example.com/"
            var data = BrowserImportData()
            data.sourceName = "Test Browser"
            data.tabs = (0..<count).map { index in
                let group = index % 5 == 4 ? nil : "Group \(index / 12)"
                return ImportTab(url: "\(base)?import=\(index)", title: "Imported \(index)", pinned: index < 3,
                                 group: group, groupID: group.map { "g-\($0)" }, groupColor: "blue", groupCollapsed: index % 24 >= 12)
            }
            data.bookmarks = (0..<min(count * 10, 4000)).map {
                ImportedBookmark(url: "\(base)?bookmark=\($0)", title: "Bookmark \($0)", folders: ["Bookmarks Bar", "Folder \($0 / 50)"])
            }
            data.history = (0..<min(count * 10, 1000)).map { Visit(url: "\(base)?visit=\($0)", title: "Visit \($0)", time: UInt64(Date().timeIntervalSince1970 * 1000) - UInt64($0) * 60_000) }
            var selection = ImportSelection()
            selection.passwords = false
            let report = await state.applyImport(data, selection: selection, to: state.activeSpaceID)
            print("IKTEST importtabs count=\(state.tabs.count) folders=\(state.folders.count) \(report.summary)")
        case "cdptype":  // <text>: inserts text into the focused field of the active Chromium page (DevTools Input)
            if let tab = c.activeController?.page as? CEFWebTab {
                c.window?.makeFirstResponder(tab.contentView)
                _ = try? await tab.devTools("Runtime.evaluate", ["expression": "document.querySelector('input[type=email],input[type=text]')?.focus()"])
                _ = try? await tab.devTools("Input.insertText", ["text": arg])
                print("IKTEST cdptype ok")
            } else { print("IKTEST cdptype not a Chromium page") }
        case "realimport":  // <browser>: today's flow on the real home folder, read only: counts what it could read, imports nothing
            let home = FileManager.default.homeDirectoryForCurrentUser
            let found = BrowserProfileDiscovery.discover(home: home, installedBrowsers: BrowserProfileDiscovery.installedBrowsers())
            guard let source = found.first(where: { $0.browser == arg && $0.preferred }) ?? found.first(where: { $0.browser == arg }) else {
                print("IKTEST realimport \(arg): not discovered"); break
            }
            print("IKTEST realimport \(arg): discovered \(source.name) at \(source.directory.lastPathComponent)")
            do {
                let grant = try await BrowserImportAccess.prepare(source)
                defer { grant?.end() }
                let data = try await Task.detached { try BrowserProfileImporter.read(source.directory, kind: source.kind, decryptWith: nil) }.value
                print("IKTEST realimport \(arg): bookmarks=\(data.bookmarks.count) history=\(data.history.count) tabs=\(data.tabs.count) cookies=\(data.cookies.count) accessIssues=\(data.accessIssues)")
                for note in data.notes { print("IKTEST realimport note: \(note.prefix(160))") }
            } catch { print("IKTEST realimport \(arg): error \(error)") }
        case "accesspanel":  // <path under home>: the folder picker at that folder; then whether its files open
            let url = FileManager.default.homeDirectoryForCurrentUser.appending(path: arg)
            let panel = NSOpenPanel()
            panel.message = "Access test: click Allow to let this test build read this folder."
            panel.prompt = "Allow"
            panel.canChooseFiles = false; panel.canChooseDirectories = true
            panel.directoryURL = url
            NSApp.activate()
            let response = panel.runModal()
            print("IKTEST accesspanel response=\(response == .OK) selected=\(panel.url?.path ?? "-")")
            let listed = (try? FileManager.default.contentsOfDirectory(atPath: url.path).count).map { "list ok (\($0))" } ?? "list denied"
            let child = ["Local State", "Bookmarks.plist", "Default/Bookmarks"].map { url.appending(path: $0) }
                .first { FileManager.default.fileExists(atPath: $0.path) }
            let opened = child.map { file in (try? FileHandle(forReadingFrom: file)).map { try? $0.close(); return "\(file.lastPathComponent) open ok" } ?? "\(file.lastPathComponent) denied" } ?? "-"
            print("IKTEST accesspanel after: \(listed); \(opened)")
            if FileManager.default.fileExists(atPath: url.appending(path: "Default/History").path) {
                let history = (try? FileHandle(forReadingFrom: url.appending(path: "Default/History"))).map { try? $0.close(); return "ok" } ?? "denied"
                print("IKTEST accesspanel after: Default/History \(history)")
            }
        case "pressure":  // <warning|critical|normal>: what macOS memory pressure makes Ikago do, in every window
            let level: BrowserMemoryPressure = arg == "critical" ? .critical : arg == "normal" ? .normal : .warning
            for window in [c] + BrowserWindows.others { await window.content.memoryManagement.reclaim(level) }
            print("IKTEST pressure \(arg) tabs=\(state.tabs.count) live=\(state.tabs.filter(\.hasLivePage).count) sleeping=\(state.tabs.filter(\.isHibernating).count)")
        case "ask":  // <location|notifications|screen>: the page asks; walks answer with permission:block|dismiss, never a macOS prompt
            let request = arg == "notifications" ? "Notification.requestPermission()"
                : arg == "screen" ? "navigator.mediaDevices.getDisplayMedia({video: true}).catch(() => {})"
                : "navigator.geolocation.getCurrentPosition(() => {}, () => {})"
            if let tab = c.activeController?.page as? CEFWebTab {
                _ = try? await tab.devTools("Runtime.evaluate", ["expression": request, "userGesture": true])
            } else if arg == "screen", let tab = c.activeController?.page as? WebKitTab {
                // A background test run's page has no focus, and getDisplayMedia refuses such a page: ask as the delegate would.
                let url = URL(string: tab.currentURL)
                tab.requestScreenShare(origin: "\(url?.scheme ?? "http")://\(url?.host ?? "")", isMainFrame: true) { _ in }
            } else { _ = try? await c.activeController?.page?.callAsync("\(request); return true") }
        case "popup":  // <url>: the page opens a window; Chromium with a click's activation, WebKit's blocker without one
            let open = "window.open(\(String(reflecting: arg))) !== null"
            if let tab = c.activeController?.page as? CEFWebTab {
                _ = try? await tab.devTools("Runtime.evaluate", ["expression": open, "userGesture": true])
            } else { _ = try? await c.activeController?.page?.callAsync("return \(open)") }
        case "importprompt":  // folder | fda | off: the card an import shows before macOS asks for access (screenshots)
            ImportAccessPrompt.shared.showForCheck(arg == "folder" ? .folder(browser: "Google Chrome", folder: "Chrome")
                : arg == "fda" ? .fullDiskAccess(browser: "Safari") : nil)
            NSApp.activate(); c.window?.makeKeyAndOrderFront(nil)
        case "windowmenu":  // prints the Window menu and whether macOS may move the window (its window management)
            if let menu = NSApp.windowsMenu {
                menu.delegate?.menuNeedsUpdate?(menu); menu.update()
                print("IKTEST windowmenu \(menu.items.map { $0.isSeparatorItem ? "-" : $0.title })")
            }
            print("IKTEST windowmovable \(c.window?.isMovable ?? false)")
        case "crashprompt":  // on | off: the card asking to report a crash, in the frontmost window (screenshots)
            CrashReports.shared.showForCheck(arg != "off")
            NSApp.activate(); c.window?.makeKeyAndOrderFront(nil)
        case "crashcard": print("IKTEST crashcard asking=\(CrashReports.shared.asking)")  // whether the card asks about a crash
        case "crashnow":  // ends Ikago the way a crash does, for the crash report the next launch asks about (IKAGO_CRASH_REPORTS=1)
            CrashReports.shared.note("test crash"); abort()
        case "pagekind":  // which engine draws the active page (the crash explorer checks every walk ran where it meant to)
            // The engine this launch runs, then the active page's kind (Ikago's own pages always use WebKit).
            print("IKTEST pagekind \(c.activeController?.page.map { String(describing: type(of: $0)) } ?? "none") engine=\(BrowserRuntime.engine.rawValue)")
        case "bluetoothprobe":  // the call Chromium makes for phone passkeys; macOS ends the app if Info.plist lacks the Bluetooth key
            print("IKTEST bluetooth paired=\((IOBluetoothDevice.pairedDevices() ?? []).count)")
        case "accessprobe":  // what macOS lets this process open in other browsers' folders: open/list only, nothing read
            let home = FileManager.default.homeDirectoryForCurrentUser
            let paths = ["Library/Application Support/Google/Chrome", "Library/Application Support/Google/Chrome/Local State",
                         "Library/Application Support/Google/Chrome/Default", "Library/Application Support/Google/Chrome/Default/Bookmarks",
                         "Library/Application Support/Google/Chrome/Default/History", "Library/Application Support/Google/Chrome/Default/Cookies",
                         "Library/Application Support/Arc/User Data", "Library/Application Support/Firefox/profiles.ini",
                         "Library/Safari", "Library/Safari/Bookmarks.plist", "Library/Safari/History.db",
                         "Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies"]
            for path in paths {
                let url = home.appending(path: path)
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { print("IKTEST access \(path): absent"); continue }
                do {
                    if isDirectory.boolValue { print("IKTEST access \(path): list ok (\(try FileManager.default.contentsOfDirectory(atPath: url.path).count))") }
                    else { try FileHandle(forReadingFrom: url).close(); print("IKTEST access \(path): open ok") }
                } catch { print("IKTEST access \(path): \((error as NSError).domain) \((error as NSError).code) \((error as NSError).userInfo[NSUnderlyingErrorKey] ?? "")") }
            }
            for profile in BrowserProfileDiscovery.discover(home: home, installedBrowsers: BrowserProfileDiscovery.installedBrowsers()) {
                print("IKTEST discovered \(profile.browser) | \(profile.name) | blocked=\(BrowserImportAccess.blockedResources(profile))")
            }
        case "cdpeval":  // <expression>: runs in the active Chromium page's main world as if from a click (probe pages only)
            if let tab = c.activeController?.page as? CEFWebTab {
                let result = try? await tab.devTools("Runtime.evaluate", ["expression": arg, "userGesture": true, "awaitPromise": false])
                print("IKTEST cdpeval \(result.map { "\($0)" }?.prefix(200) ?? "failed")")
            }
        case "cdpenter":  // Return through DevTools Input, a trusted key press for the page whether or not Ikago is active
            if let tab = c.activeController?.page as? CEFWebTab {
                for type in ["rawKeyDown", "char", "keyUp"] {
                    _ = try? await tab.devTools("Input.dispatchKeyEvent", ["type": type, "key": "Enter", "code": "Enter",
                                                                          "windowsVirtualKeyCode": 13, "text": type == "char" ? "\r" : ""])
                }
                print("IKTEST cdpenter ok")
            }
        case "returnkey":  // a real Return through AppKit, so Ikago's key monitors see it as they see a person's
            if let window = c.window, let responder = window.firstResponder { print("IKTEST returnkey responder=\(type(of: responder))") }
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: c.window?.windowNumber ?? 0, context: nil, characters: "\r",
                                                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
                    NSApp.postEvent(event, atStart: false)
                }
            }
        case "deactivate": NSApp.deactivate()  // what ⌘Tab to another app does to Ikago
        case "activate": NSApp.activate(); c.window?.makeKeyAndOrderFront(nil)
        case "apptoggle":  // <times>: deactivate and reactivate, 0.4 s apart, like ⌘Tab away and back
            for _ in 0..<(Int(arg) ?? 5) {
                NSApp.deactivate(); try? await Task.sleep(for: .milliseconds(400))
                NSApp.activate(); c.window?.makeKeyAndOrderFront(nil); try? await Task.sleep(for: .milliseconds(400))
            }
            print("IKTEST apptoggle done")
        case "open": c.open(arg, inNewTab: false)
        case "close":  // ⌘W, but never on an empty Space, where it closes the window (and the last one quits Ikago)
            if state.activeTabID == nil { print("IKTEST close skipped: no tab, it would close the window") } else { c.closeCurrentTab(nil) }
        case "reopen": c.reopenClosedTab(nil)
        case "split": c.splitView(nil)
        case "unsplit": c.unsplitView(nil)
        case "rotate": c.toggleSplitOrientation(nil)
        case "pin": c.togglePinTab(nil)
        case "next": c.nextTab(nil)
        case "select": state.selectTab(at: (Int(arg) ?? 1) - 1)
        case "sleeptab":
            if let number = Int(arg), number > 0, let tab = state.orderedSidebarTabs[safe: number - 1] {
                _ = state.unloadTab(tab.id)
            }
        case "sidebar": c.toggleSidebar()
        case "rail": c.toggleCompactSidebar(nil)
        case "frames":  // window, shell and active page geometry
            print("IKTEST sidebar visible=\(state.sidebarVisible) compact=\(String(describing: state.browserPreferences.sidebarCompact)) rail=\(state.showsSidebarRail) immersive=\(state.isFullScreen) peeking=\(c.chrome.peeking) lights=\(c.railControls.isShown) \(c.railControls.debugFrame)")
            if let w = c.window, let content = w.contentView {
                print("IKTEST frames window=\(w.frame) content=\(content.frame) shell=\(content.subviews.first?.frame ?? .zero) safe=\(content.safeAreaInsets)")
                if let page = c.activeController?.page?.contentView {
                    var v: NSView? = page
                    while let x = v, x !== content { print("IKTEST   \(type(of: x)) frame=\(x.frame) safe=\(x.safeAreaInsets)"); v = x.superview }
                    if let web = page as? WKWebView { print("IKTEST   obscured=\(web.obscuredContentInsets)") }
                }
            }
        case "layout": LayoutSwitch.set(tabs: arg == "tabs", state: state)  // sidebar | tabs
        case "mode": if let m = ColorMode(rawValue: arg) { state.colorMode = m }
        case "spacecolors":  // <light hex>,<dark hex>: the active Space's own colors, as Settings' Light and Dark set them
            let hexes = arg.split(separator: ",").compactMap { UInt32($0, radix: 16) }
            if hexes.count == 2 { state.setColors(SpaceColors(light: hexes[0], dark: hexes[1]), for: state.activeSpaceID) }
        case "preset": if let p = SpaceColors.presets.first(where: { $0.name.lowercased() == arg }) { state.setColors(p.colors, for: state.activeSpaceID) }
        case "peek": c.chrome.peek()
        case "movetowindow": if let id = state.activeTabID { c.moveToNewWindow(id) }  // Move Tab to New Window
        case "closewindow": BrowserWindows.others.last?.window?.close()  // the most recent window after the first
        case "keywindow":  // which window is key and main, and every window on screen (focus after launch)
            func name(_ w: NSWindow?) -> String { w.map { "\(type(of: $0))#\($0.windowNumber)" } ?? "nil" }
            print("IKTEST keywindow key=\(name(NSApp.keyWindow)) main=\(name(NSApp.mainWindow)) active=\(NSApp.isActive) " +
                  "visible=\(NSApp.windows.filter(\.isVisible).map { "\(name($0)) canKey=\($0.canBecomeKey) level=\($0.level.rawValue)" })")
        case "windows":  // every regular window: its tabs and frame
            for (i, w) in BrowserWindows.all.enumerated() {
                print("IKTEST window \(i) tabs=\(w.state.tabs.map(\.url)) active=\(w.state.activeTab?.url ?? "-") frame=\(w.window.map { NSStringFromRect($0.frame) } ?? "-")")
            }
        case "peeklink": c.peekLink(arg)  // the Shift-click link preview
        case "layoutprobe": await LayoutSwitchProbe.run(c, switches: Int(arg) ?? 4)
        case "relaunch": AppRelaunch.relaunch(URL(fileURLWithPath: arg))  // Opens this app instead of Ikago.
        case "engine":  // Chooses an engine in Settings without relaunching.
            if let engine = BrowserEngine(rawValue: arg) { state.browserPreferences.preferredEngine = engine; state.saveNow() }
        case "page": if let p = InternalPage(rawValue: arg) { c.openPage(p) }
        case "pinpage": if let p = InternalPage(rawValue: arg) { c.pinPage(p) }  // "Pin as Tab" on that page's button
        case "newlayout": state.chromeLayout = state.addressInBar ? .addressInBar : .addressInSidebar  // a new profile's buttons
        case "mute": c.toggleMuteTab(nil)
        case "zoomin": c.zoomInPage(nil)
        case "palette": c.showCommandPalette(newTab: arg == "new")
        case "commandbar": c.showCommandBar()  // ⇧⌘K: the floating command bar, scoped to actions
        case "paletteclose": c.dismissCommandPalette()  // Esc out of the address field or command bar
        case "palettecommit": c.palette.query = arg; c.palette.commit()  // <text>: types into the open address field and presses Return
        case "palettequery": c.palette.userEdited(arg)
        case "palettescope": _ = c.palette.toggleScope(Int(arg) ?? 0)
        case "palettedown": c.palette.moveSelection(1); c.palette.query = c.palette.query  // same text written back
        case "suggestions": print("IKTEST suggestions \(c.palette.selection) " + c.palette.suggestions.map(\.title).joined(separator: " | "))
        case "suggestionkinds": print("IKTEST suggestionkinds " + c.palette.suggestions.map { "\($0.source)" }.joined(separator: ","))
        case "find": c.showFindBar(); c.find.text = arg; c.find.search()
        case "findclose": c.closeFindBar()
        case "js":  // function body in the isolated world (may await, must return); prints the result
            do {
                let result = try await c.activeController?.page?.callAsync(arg)
                print("IKTEST js \(result.map { "\($0)" } ?? "nil")")
            } catch { print("IKTEST js error \(error.localizedDescription)") }
        case "pip":  // the media island's PiP button on the active tab, then the page's video presentation
            if let id = state.activeTabID {
                let tab = state.tab(id)
                print("IKTEST pip before hasVideo=\(tab?.playback.hasVideo ?? false) playing=\(tab?.playback.playing ?? false) engine=\(tab?.engine.map { "\($0)" } ?? "-")")
                if let web = (c.activeController?.page as? WebKitTab)?.webView {
                    let names = ["_updateMediaPlaybackControlsManager", "_canTogglePictureInPicture", "_togglePictureInPicture", "_isPictureInPictureActive"]
                    web.perform(NSSelectorFromString(names[0]))
                    try? await Task.sleep(for: .milliseconds(300))
                    var can = "n/a"
                    if let imp = web.method(for: NSSelectorFromString(names[1])), web.responds(to: NSSelectorFromString(names[1])) {
                        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
                        can = "\(unsafeBitCast(imp, to: Getter.self)(web, NSSelectorFromString(names[1])))"
                    }
                    let prefs = web.configuration.preferences
                    let keys = ["allowsPictureInPictureMediaPlayback", "_allowsPictureInPictureMediaPlayback", "pictureInPictureAPIEnabled", "_pictureInPictureAPIEnabled"]
                    print("IKTEST pip prefs " + keys.map { key in prefs.responds(to: NSSelectorFromString(key)) ? "\(key)=\(prefs.value(forKey: key) ?? "nil")" : "\(key)=-" }.joined(separator: " "))
                    let enabled = try? await c.activeController?.page?.callAsync("return String(document.pictureInPictureEnabled) + ' supports=' + String(document.querySelector('video')?.webkitSupportsPresentationMode?.('picture-in-picture'))")
                    print("IKTEST pip document \(enabled.map { "\($0)" } ?? "nil")")
                    print("IKTEST pip spi responds=\(names.map { web.responds(to: NSSelectorFromString($0)) }) canToggle=\(can)")
                }
                _ = try? await c.activeController?.page?.callAsync("""
                    window.__ikModes = []; const v = document.querySelector('video');
                    v?.addEventListener('webkitpresentationmodechanged', () => window.__ikModes.push(v.webkitPresentationMode));
                    v?.addEventListener('enterpictureinpicture', () => window.__ikModes.push('enter'));
                    v?.addEventListener('leavepictureinpicture', () => window.__ikModes.push('leave'));
                    return true
                    """)
                if arg == "script", let page = c.activeController?.page {
                    do { try MediaPictureInPicture.finish(try await page.callAsync(MediaPictureInPicture.source), page: page) }
                    catch { print("IKTEST pip script error \(error.localizedDescription)") }
                } else if arg == "standard" {
                    let r = try? await c.activeController?.page?.callAsync("try { await document.querySelector('video').requestPictureInPicture(); return 'ok' } catch (e) { return 'error ' + e.name + ': ' + e.message }")
                    print("IKTEST pip standard \(r.map { "\($0)" } ?? "nil")")
                } else {
                    c.pictureInPicture(id)
                }
                try? await Task.sleep(for: .seconds(2))
                let modes = try? await c.activeController?.page?.callAsync("return JSON.stringify(window.__ikModes)")
                print("IKTEST pip events \(modes.map { "\($0)" } ?? "nil")")
                let mode = try? await c.activeController?.page?.callAsync("const v = document.querySelector('video'); return v ? String(v.webkitPresentationMode ?? '') + ' pipElement=' + String(document.pictureInPictureElement === v) + ' src=' + (v.currentSrc || '').slice(0, 30) : 'no video'")
                let sheet = c.window?.attachedSheet.map { _ in "alert" } ?? "none"
                print("IKTEST pip after \(mode.map { "\($0)" } ?? "nil") sheet=\(sheet) windows=\(NSApp.windows.filter(\.isVisible).map { $0.title })")
            }
        case "permission":  // answer the visible permission prompt: visit | day | always | block | dismiss (allow = always)
            let grant = arg == "allow" ? .always : PermissionGrant(rawValue: arg)
            c.finishPermission(grant.map { .allow($0) } ?? (arg == "block" ? .block : .dismiss))
        case "snapshot": snapshot(c.window, to: arg)
        case "updatecard":  // security | features | both | download | downloading | installing | uptodate | later | off, then ",ready" for one downloaded, ",settings" for Settings ▸ About's rows,
                            // ",host" to show it as in the window that was frontmost last, ",nohost" as in any other
            let kind = arg.split(separator: ",").first.map(String.init) ?? ""
            let chromiumNote = "**Chromium 157.0.8123.45:** the latest security and stability fixes from the Chromium project."
            let security = kind == "security" || kind == "both"
            let notes = kind == "security" ? [chromiumNote]
                : kind == "download" ? ["**Download needed:** copies before 0.5.1 can't install this update by themselves. [Download Ikago 0.5.1 from GitHub](https://github.com/FraudMomo/Ikago/releases/latest), open the DMG and drag Ikago to Applications to replace your copy."]
                : ["**Top Tabs:** the toolbar has its own controls, and the bar's height is yours to choose.",
                   "**Downloads:** Download Image and Download Linked File work in every page's menu."] + (kind == "both" ? [chromiumNote] : [])
            let summary = UpdateSummary(version: security ? "0.4.2" : "0.5.0", security: security,
                                        chromium: security ? "157.0.8123.45" : nil, notes: notes,
                                        downloadPage: kind == "download" ? URL(string: "https://github.com/FraudMomo/Ikago/releases/latest") : nil)
            // Shots are taken with the window behind others; host / nohost show what an inactive Ikago does.
            AppUpdates.showsRowsForShots = arg.contains(",settings")  // Settings ▸ About's rows too, for screenshots
            let host = arg.hasSuffix(",host"), live = host || arg.hasSuffix(",nohost")
            UpdatePrompt.presentsInBackground = !live
            AppUpdates.shared.prompt.host = host ? ObjectIdentifier(c.chrome) : nil
            // "later": the card put away, the update still on offer (Settings ▸ About's row and its What's New).
            AppUpdates.shared.prompt.available = kind == "off" ? nil : summary
            AppUpdates.shared.prompt.phase = switch kind {
            case "off", "later": nil
            case "downloading": .downloading(summary, fraction: 0.42)
            case "installing": .installing(summary)
            case "uptodate": .upToDate
            default: .found(summary, downloaded: arg.contains(",ready"))
            }
            if !live { NSApp.activate(); c.window?.makeKeyAndOrderFront(nil) }
        case "updatenotes": c.chrome.showsUpdateNotes = arg != "off"  // the release notes of the update on offer
        case "agentlist": c.chrome.showsAgentList = arg != "off"  // the agent card, opened in place
        case "agentshover": AgentsHideProbe.shared.isForced = arg != "off"  // the Agents group's hide button, shown without a pointer
        case "groupsbarhover": AgentsHideProbe.shared.isBarForced = arg != "off"  // the groups' bar's buttons, shown without a pointer
        case "groupplus": AgentsHideProbe.shared.isGroupPlusForced = arg != "off"  // every group's New Tab in Group plus, without a pointer
        case "agentdismiss": c.chrome.dismissedAgents = AgentOverview(state: state, activity: .shared).signature  // closes the agent card
        case "whatsnew":  // pill | sheet | off: Ikago just updated, with sample notes
            WhatsNew.shared.showSample(arg == "off" ? nil : WhatsNew.Notes(version: "0.9.1", security: false, chromium: nil, notes: [
                "**Agents:** connect Claude, Claude Code and Codex in one click from Settings ▸ Agents.",
                "**Cleaner cards:** prompts, sheets and the sidebar's cards share one calm look, with no outlines.",
                "**Sidebar:** fold every group at once from the line above New Tab."]))
            c.chrome.showWhatsNew = arg == "sheet"
        case "foldgroups": state.setSpaceGroupsOpen(arg == "open")  // closed | open: every group of the Space
        case "tabnumbers": c.chrome.showsTabNumbers = arg != "off"  // on | off: the ⌘-held tab numbers
        case "showgroups": withAnimation(.ikago) { state.setSpaceGroupsHidden(false) }  // as a click on the "groups hidden" line does, not waited for
        case "hidegroups": state.setSpaceGroupsHidden(arg != "off")  // on | off: the sidebar's Hide Groups
        case "popovershot":  // <png>: the open popover's own window
            if let popover = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }) {
                PeekShot.save(window: popover.windowNumber, to: arg)
            } else {
                print("IKTEST popovershot none")
            }
        case "closeagents": if let id = state.agentsFolder?.id { c.hideGroup(id) }
        case "quicknote": c.showQuickNote(nil)  // opens the quick note, or closes it
        case "typefocused": (c.window?.firstResponder as? NSTextView)?.insertText(arg, replacementRange: NSRange(location: NSNotFound, length: 0))  // <text>: typed into the focused text view (a note, a field)
        case "windowshot":  // <png>: the window as it appears on screen, glass and pages included
            if let window = c.window, let content = window.contentView { _ = PeekShot.measure(content, window: window, save: arg) }
        case "viewshot":  // <png>: the window's views drawn into an image by AppKit itself, so it works on a locked screen (no glass, no web content,
            // and a flipped layer's masked corners come out mirrored: check page corners with windowshot)
            if let content = c.window?.contentView, let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                content.cacheDisplay(in: content.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arg))
            }
        case "menushot":  // <png>: the open menu (a menu that a click on a control opened), as it appears on screen
            let pid = Int(ProcessInfo.processInfo.processIdentifier)
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            let menu = list.first { $0[kCGWindowOwnerPID as String] as? Int == pid && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow)) }
            if let number = menu?[kCGWindowNumber as String] as? Int { PeekShot.save(window: number, to: arg) }
            print("IKTEST menushot \(menu == nil ? "none" : "saved")")
        case "windowstack": RailHoverShots.save(c, to: arg)
        case "windowfill":  // <png>: the window with a saturated color over all of it, so the window's own corner shape shows
            if let window = c.window, let content = window.contentView {
                let fill = NSView(frame: content.bounds)
                fill.wantsLayer = true
                fill.layer?.backgroundColor = NSColor.systemPink.cgColor
                content.addSubview(fill)
                try? await Task.sleep(for: .seconds(0.6))
                _ = PeekShot.measure(content, window: window, save: arg)  // a name ending "@2x.png" is saved at the display's scale
                print("IKTEST windowfill scale=\(window.backingScaleFactor) screen=\(window.screen?.backingScaleFactor ?? 0)")
                fill.removeFromSuperview()
            }
        case "corners": corners(c, to: arg)
        case "fullscreen":  // toggles window full screen, then reports every window of the app (arg "notch": on a notched screen)
            if arg == "notch", let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }), let w = c.window {
                w.setFrame(NSRect(x: screen.frame.midX - 600, y: screen.frame.midY - 380, width: 1200, height: 760), display: true)
                try? await Task.sleep(for: .seconds(1))
            }
            c.window?.toggleFullScreen(nil)
            try? await Task.sleep(for: .seconds(2))
            for w in NSApp.windows where w.isVisible {
                print("IKTEST window \(type(of: w)) frame=\(w.frame) alpha=\(w.alphaValue) fs=\(w.styleMask.contains(.fullScreen)) main=\(w === c.window) screen=\(w.screen?.frame ?? .zero) onSpace=\(w.isOnActiveSpace) occluded=\(!w.occlusionState.contains(.visible)) content=\(w.contentView.map { "\($0.frame) hidden=\($0.isHidden) alpha=\($0.alphaValue)" } ?? "nil")")
            }
        case "pageshot":  // the page itself, rendered by WebKit
            if let image = try? await c.activeController?.page?.snapshot(), let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: arg))
                print("IKTEST pageshot \(arg) \(Int(image.size.width))x\(Int(image.size.height))")
            }
        case "settings": c.showSettings()
        case "cleardata": if arg == "off" { c.chrome.showClearData = false } else { c.showClearData() }
        case "back": c.goBack()
        case "scrollprobe":  // <seconds>: scrolls the page smoothly while sampling CPU (app + its WebKit processes)
            let seconds = Double(arg) ?? 8
            let sampler = PerformanceSampler()
            var samples: [PerformanceSample] = []
            sampler.start { samples.append($0) }
            let page = c.activeController?.page
            Task { _ = try? await page?.callAsync("const end = Date.now() + \(Int(seconds * 1000)); while (Date.now() < end) { window.scrollBy(0, 24); await new Promise(r => requestAnimationFrame(r)); } return true") }
            try? await Task.sleep(for: .seconds(seconds + 1))
            sampler.stop()
            let cpu = samples.dropFirst().map(\.cpu)
            let app = samples.dropFirst().map { $0.rows.filter { $0.name.hasPrefix("Ikago") }.reduce(0) { $0 + $1.cpu } }
            let web = samples.dropFirst().map { $0.rows.filter { $0.name.contains("WebContent") }.reduce(0) { $0 + $1.cpu } }
            func avg(_ v: [Double]) -> Int { v.isEmpty ? 0 : Int(v.reduce(0, +) / Double(v.count)) }
            print("IKTEST scrollprobe total avg=\(avg(cpu))% max=\(Int(cpu.max() ?? 0))% app=\(avg(app))% webcontent=\(avg(web))%")
        case "siteinfoclick":  // hovers the Top Tabs address bar, clicks its site button, reports the card
            guard let window = c.window, let field = c.chrome.addressFieldFrame, let height = window.contentView?.bounds.height else {
                print("IKTEST siteinfoclick no address frame"); break
            }
            let point = NSPoint(x: field.maxX - 15, y: height - field.midY)
            func send(_ type: NSEvent.EventType) {
                if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .mouseMoved ? 0 : 1) {
                    window.sendEvent(event)
                }
            }
            send(.mouseMoved)
            try? await Task.sleep(for: .milliseconds(400))
            send(.leftMouseDown); send(.leftMouseUp)
            try? await Task.sleep(for: .milliseconds(500))
            print("IKTEST siteinfoclick shown=\(c.chrome.showSiteInfo) palette=\(c.chrome.showPalette) editing=\(c.chrome.inlineAddress)")
        case "unexportedlogins":  // <n>[,ignore]: n logins saved in Ikago and not in Apple Passwords (test passwords); ignore sets them aside
            let seed = arg.split(separator: ",").map(String.init)
            _ = try? PasswordVault.shared.add((0..<(Int(seed.first ?? "") ?? 3)).map {
                .init(url: "https://site\($0 + 1).test", title: nil, username: "user\($0 + 1)", password: "test password \($0 + 1)", savedHere: true)
            })
            if seed.contains("ignore") { try? PasswordVault.shared.ignoreUnexported() }
        case "settingsshot":  // <category>[/<section page>][@<w>[x<h>]]|<png>: Settings drawn offscreen at a window's size
            let parts = arg.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { break }
            let sized = parts[0].split(separator: "@").map(String.init)
            let names = sized[0].split(separator: "/").map(String.init)
            // @<width> or @<width>x<height>, for long pages.
            let size = (sized.dropFirst().first ?? "").split(separator: "x").compactMap { Double($0) }
            let width = CGFloat(size.first ?? 1180), height = CGFloat(size.count > 1 ? size[1] : 820)
            if let category = SettingsCategory(rawValue: names[0]) { state.settingsCategory = category }
            if names.count > 1 { state.settingsSubpage[state.settingsCategory] = names[1] }
            let colors = state.palette
            let host = NSHostingView(rootView: SettingsPage(state: state, commands: c)
                .environment(\.colorScheme, colors.isDark ? .dark : .light).environment(\.pagePalette, colors).tint(colors.accent))
            host.frame = NSRect(x: 0, y: 0, width: width, height: height)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            try? await Task.sleep(for: .milliseconds(600))
            host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: parts[1]))
            }
            window.contentView = nil
        case "typefast":  // new|current[,delay ms]: ⌘T or ⌘L, two letters, more after the field's re-focus; prints the text
            let typeArgs = arg.split(separator: ",").map(String.init)
            c.showCommandPalette(newTab: typeArgs.first != "current")
            func typeKeys(_ text: String) async {
                guard let window = c.window else { return }
                for ch in text {
                    for type: NSEvent.EventType in [.keyDown, .keyUp] {
                        if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, characters: String(ch),
                                                        charactersIgnoringModifiers: String(ch), isARepeat: false, keyCode: 0) {
                            window.sendEvent(event)
                        }
                    }
                    try? await Task.sleep(for: .milliseconds(40))
                }
            }
            try? await Task.sleep(for: .milliseconds(Int(typeArgs.dropFirst().first ?? "") ?? 20))
            await typeKeys("go")
            print("IKTEST typefast early query=\(c.palette.query) responder=\(c.window?.firstResponder.map { String(describing: Swift.type(of: $0)) } ?? "nil")")
            try? await Task.sleep(for: .milliseconds(600))
            await typeKeys("ogle")
            try? await Task.sleep(for: .milliseconds(200))
            print("IKTEST typefast \(arg) query=\(c.palette.query)")
        case "peekshot":  // <dir>: Open as Tab on a page with a red top strip and blue bottom strip; captures the window
            for (label, keep) in [("normal", false), ("kept", true)] {
                let url = "https://example.com/?peekshot-\(label)"
                if keep {
                    c.peekLink(url)
                    for _ in 0..<60 where c.peekController?.page?.isLoading != false { try? await Task.sleep(for: .milliseconds(100)) }
                    try? await Task.sleep(for: .milliseconds(500))
                    c.openPeek()
                } else {
                    c.open(url, inNewTab: true)
                }
                try? await Task.sleep(for: .seconds(2))
                guard let page = c.activeController?.page else { continue }
                _ = try? await page.callAsync("""
                    for (const [id, css] of [['ik-top', 'top:0'], ['ik-bottom', 'bottom:0']]) {
                      let el = document.getElementById(id) || document.body.appendChild(Object.assign(document.createElement('div'), {id}));
                      el.style.cssText = 'position:fixed;left:0;right:0;height:12px;z-index:2147483647;' + css + ';background:' + (id === 'ik-top' ? '#ff0000' : '#0000ff');
                    }
                    return true
                    """)
                try? await Task.sleep(for: .milliseconds(600))
                print("IKTEST peekshot \(label) \(PeekShot.measure(page.contentView, window: c.window, save: arg.isEmpty ? nil : arg + "/peek-\(label).png"))")
            }
        case "passwordpopup":  // <host>: the real login list for that site's saved logins, left open (demo screenshots)
            if let window = c.window, let content = window.contentView {
                let field = NSRect(x: content.bounds.midX - 160, y: content.bounds.height - 200, width: 320, height: 36)
                let logins = PasswordVault.shared.matches(for: arg)
                Task { _ = await PasswordSuggestionsPresenter.shared.present(logins, site: PasswordVault.site(arg), anchor: field, in: window) }
                try? await Task.sleep(for: .milliseconds(400))
                print("IKTEST passwordpopup \(arg) logins=\(logins.count)")
            }
        case "passwordpopupexpand": PasswordSuggestionsPresenter.shared.toggle(arg)  // <username>
        case "passwordpopupsearch": PasswordSuggestionsPresenter.shared.search(arg)  // <text>
        case "passwordpopupclose": PasswordSuggestionsPresenter.shared.dismiss()
        case "keypage":  // brings the window forward and gives the page the keyboard, as a click would
            NSApp.activate(ignoringOtherApps: true)
            c.window?.makeKeyAndOrderFront(nil)
            if let view = c.activeController?.page?.contentView { c.window?.makeFirstResponder(view) }
            if arg == "tab", let window = c.window {  // then a real Tab key, which moves focus as the person's would
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, characters: "\t",
                                                    charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48) { window.sendEvent(event) }
                }
            }
        case "extensionaccesscard":  // <png>: the card an extension's first visit shows (one extension), captured with the window
            if let content = c.window?.contentView {
                let ext = ExtensionDescriptor(key: "check", name: "uBlock Origin Lite", engine: .webkit,
                                              icon: NSImage(systemSymbolName: "shield.lefthalf.filled", accessibilityDescription: nil),
                                              patterns: ["<all_urls>"], abilities: [])
                c.chrome.extensionAccessOffer = ExtensionAccessOffer(site: "chatgpt.com", extensions: [ext])
                try? await Task.sleep(for: .milliseconds(800))
                print("IKTEST extensionaccesscard \(PeekShot.measure(content, window: c.window, save: arg))")
                c.chrome.extensionAccessOffer = nil
            }
        case "passwordlist":  // <png>: the login list under a sample field over the current page, captured with the window
            if let window = c.window, let content = window.contentView {
                let logins = ["sam@example.com", "work@example.com", "test.account"].map {
                    PasswordVault.Login(id: UUID(), site: "example.com", title: nil, username: $0, secret: Data(), created: 0)
                }
                let field = NSRect(x: content.bounds.midX - 160, y: content.bounds.height - 260, width: 320, height: 36)
                Task { _ = await PasswordSuggestionsPresenter.shared.present(logins, site: "example.com", anchor: field, in: window) }
                try? await Task.sleep(for: .milliseconds(400))
                // The real Touch ID indicator, as on a Mac with Touch ID (test runs leave it off): it shows, and is
                // closed with the list.
                if LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) {
                    c.chrome.passwordSuggestions?.touch = LAContext()
                }
                PasswordSuggestionsPresenter.shared.select(1)
                try? await Task.sleep(for: .milliseconds(600))
                print("IKTEST passwordlist \(PeekShot.measure(content, window: window, save: arg))")
                PasswordSuggestionsPresenter.shared.dismiss()
            }
        case "devices":  // [<png>]: reads Safari's synced tabs (counts only), then shows the list and captures the window
            let model = SafariSyncedTabsModel.shared
            await model.refresh()
            let tabs = model.tabs
            print("IKTEST devices denied=\(model.denied) devices=\(tabs.devices.map { "\($0.kind):\($0.tabs.count)" }) groups=\(tabs.groups.map { "\($0.tabs.count)\($0.profile == nil ? "" : "p")" }) updated=\(tabs.updated.map { "\($0)" } ?? "nil")")
            if !arg.isEmpty, let window = c.window, let content = window.contentView {
                state.browserPreferences.safariDeviceTabs = true
                if !state.chromeLayout.contains(.devices) { state.chromeLayout.place(.devices, in: .sidebarTop) }
                try? await Task.sleep(for: .milliseconds(300))
                c.toggleDevices()
                try? await Task.sleep(for: .milliseconds(1200))
                print("IKTEST devicesshot \(PeekShot.measure(content, window: window, save: arg))")
            }
        case "railpoint":  // <points from the rail's top>|off[,<png prefix>[,<ms>]]: a pretend pointer on the rail, for looking at its
            // hover effect; with a prefix, the window and the effects' window each saved as <prefix>-<n>.png
            let model = c.chrome.rail
            // ,<ms> after the prefix captures that soon instead, mid-animation.
            let parts = arg.split(separator: ",", maxSplits: 2).map(String.init)
            if parts.first == "off" { model.pretendPointer = .some(nil) }
            else if let surface = model.surface, let rect = surface.windowRect, let effect = state.browserPreferences.railHoverEffect {
                model.pretendPointer = .some(NSPoint(x: rect.midX, y: rect.maxY - (Double(parts.first ?? "") ?? 100)))
                model.startForCheck(rail: surface, effect: effect)
            }
            try? await Task.sleep(for: .milliseconds(parts.count > 2 ? Int(parts[2]) ?? 700 : 700))
            let windows = NSApp.windows.filter { ($0 === c.window || $0.parent === c.window) && $0.isVisible }
            if parts.count > 1 { for (n, window) in windows.enumerated() { PeekShot.save(window: window.windowNumber, to: "\(parts[1])-\(n).png") } }
            print("IKTEST railpoint phase=\(model.phase) windows=\(windows.count) button=\(model.buttonLabel?.text ?? "none") overlay=\(model.overlayOnScreen)")
            print("IKTEST railpoint hovered=\(model.hovered.map { "\($0.key.kind) \(Int($0.tile.midY))" } ?? "none") neighbours=\(model.neighbours.map { "\($0.key.kind) \(Int($0.tile.midY))" })")
            print("IKTEST railpoint registered=\(model.registrationsForCheck)")
            print("IKTEST railpoint tiles=\(model.growableTilesForCheck.map { Int($0.tile.midY) }) rail=\(model.surface?.windowRect.map { "\(Int($0.minY))-\(Int($0.maxY))" } ?? "none")")
        case "dragregion":  // <x>,<y from the window's top>…: whether macOS itself moves the window at each point (`TitlebarDragRegion`)
            if let window = c.window {
                let region = TitlebarDragRegion(window: window)
                let points = arg.split(separator: ";").flatMap { $0.split(separator: " ") }.map { $0.split(separator: ",").compactMap { Double($0) } }
                print("IKTEST dragregion " + points.filter { $0.count == 2 }.map { p in
                    let drags = region?.drags(at: NSPoint(x: p[0], y: window.frame.height - p[1]))
                    return "\(Int(p[0])),\(Int(p[1]))=\(drags.map { $0 ? "drags" : "-" } ?? "unknown")"
                }.joined(separator: " "))
            }
        case "railclickat":  // <points from the rail's top>[,<points from its left>]: a click sent to the window that takes it (Magnify's overlay
            // while it takes the pointer, else the browser window), then what the rail hides
            let overlay = NSApp.windows.first { $0.parent === c.window && $0.isVisible && $0.alphaValue > 0 && !$0.ignoresMouseEvents }
            let offsets = arg.split(separator: ",").compactMap { Double($0) }
            if let window = overlay ?? c.window, let rect = c.chrome.rail.surface?.windowRect, let y = offsets.first {
                let point = NSPoint(x: offsets[safe: 1].map { rect.minX + $0 } ?? rect.midX, y: rect.maxY - y)
                let hit = window.contentView?.superview?.hitTest(window.contentView?.superview?.convert(point, from: nil) ?? point)
                print("IKTEST railclickat window=\(overlay == nil ? "browser" : "overlay") hit=\(hit.map { String(describing: type(of: $0)) } ?? "none")")
                for type: NSEvent.EventType in [.mouseMoved, .leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        window.sendEvent(event)
                    }
                    try? await Task.sleep(for: .milliseconds(80))
                }
                try? await Task.sleep(for: .milliseconds(400))
            }
            print("IKTEST railclickat pins=\(state.hidesRailPins) groups=\(state.hidesSpaceGroups) compact=\(state.sidebarIsRail) palette=\(c.chrome.showPalette)")
        case "railhit":  // what receives a click on each of the rail's drawn traffic lights
            if let host = c.railControls.hostView, let window = c.window, let frame = window.contentView?.superview {
                // The lights where they are now (window coordinates); the host can be larger than them in the rail.
                let lights = c.railControls.lightRects(in: window)
                for (i, light) in lights.enumerated() {
                    let p = frame.convert(NSPoint(x: light.midX, y: light.midY), from: nil)
                    var chain: [String] = []
                    var v = frame.hitTest(p)
                    while let view = v, chain.count < 6 { chain.append(String(describing: type(of: view))); v = view.superview }
                    print("IKTEST railhit \(i) host=\(host.frame) hit=\(chain.joined(separator: " < "))")
                }
                if arg == "click", lights.count == 3 {
                    // A real click on Minimize (the second light).
                    let point = NSPoint(x: lights[1].midX, y: lights[1].midY)
                    for type: NSEvent.EventType in [.mouseMoved, .leftMouseDown, .leftMouseUp] {
                        if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                            window.sendEvent(event)
                        }
                        try? await Task.sleep(for: .milliseconds(150))
                    }
                    // The Dock's minimize animation can take a while for an app in the background.
                    for _ in 0..<30 where !window.isMiniaturized { try? await Task.sleep(for: .milliseconds(100)) }
                    print("IKTEST railhit minimized=\(window.isMiniaturized)")
                    window.deminiaturize(nil)
                }
                if arg == "zoom" || arg == "close", lights.count == 3 {
                    // A real click on Full Screen (the third light) or Close (the first). Closing the last window quits
                    // the app, so the result is read straight after the click.
                    let light = arg == "zoom" ? lights[2] : lights[0]
                    let point = NSPoint(x: light.midX, y: light.midY)
                    for type: NSEvent.EventType in [.mouseMoved, .leftMouseDown, .leftMouseUp] {
                        if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                            window.sendEvent(event)
                        }
                        if type != .leftMouseUp { try? await Task.sleep(for: .milliseconds(150)) }
                    }
                    for _ in 0..<40 where arg == "zoom" ? !window.styleMask.contains(.fullScreen) : window.isVisible {
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    print("IKTEST railhit \(arg) fullscreen=\(window.styleMask.contains(.fullScreen)) visible=\(window.isVisible)")
                }
                print("IKTEST railhit subviews=\(c.window?.contentView?.subviews.map { "\(type(of: $0))" } ?? [])")
            } else { print("IKTEST railhit none") }
        case "siteinfoshot":  // <png>: the site popover's content, drawn on the page color
            let colors = state.palette
            let host = NSHostingView(rootView: SiteInfoPopoverPreview.view(state: state, commands: c)
                .background(colors.pageBackground).environment(\.colorScheme, colors.isDark ? .dark : .light))
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            try? await Task.sleep(for: .milliseconds(300))
            host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arg))
            }
        case "resizeprobe":  // install: record the first tab's resizes and scroll it; report: print them
            guard let page = c.content.controller(for: state.sidebarOrder.first { !$0.pinned }?.id ?? "")?.page else { break }
            if arg == "install" {
                _ = try? await page.callAsync("document.body.style.height = '20000px'; window.scrollTo(0, 5000); window.__ikSizes = []; addEventListener('resize', () => window.__ikSizes.push(innerWidth + 'x' + innerHeight)); return true")
            } else {
                let report = try? await page.callAsync("return JSON.stringify({sizes: window.__ikSizes, scroll: scrollY})")
                print("IKTEST resizeprobe \(report.map { "\($0)" } ?? "nil")")
            }
        case "searchselection":  // selects the page's heading, runs the menu's Search in Ikago, prints the tabs
            guard let web = (c.activeController?.page as? WebKitTab)?.webView as? FileDropWebView else { break }
            _ = try? await c.activeController?.page?.callAsync("const r = document.createRange(); r.selectNodeContents(document.querySelector('h1') || document.body); getSelection().removeAllRanges(); getSelection().addRange(r); return getSelection().toString()")
            let menu = NSMenu()
            let item = NSMenuItem(title: "Search With Google", action: NSSelectorFromString("_searchWeb:"), keyEquivalent: "")
            item.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierSearchWeb")
            menu.addItem(item)
            let event = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 100, y: 100), modifierFlags: [], timestamp: 0,
                                           windowNumber: c.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            web.configurePageMenu(menu, event: event)
            print("IKTEST searchselection items=\(menu.items.map(\.title))")
            if let index = menu.items.firstIndex(where: { $0.title == "Search in Ikago" }) { menu.performActionForItem(at: index) }
            try? await Task.sleep(for: .seconds(1))
            print("IKTEST searchselection tabs=\(state.tabs.map(\.url))")
        case "downloadmenu":  // <image|link>: WebKit's Download item for the element at (100, 100), then the downloads
            guard let web = (c.activeController?.page as? WebKitTab)?.webView as? FileDropWebView else { break }
            let menu = NSMenu()
            let item = NSMenuItem(title: "Download", action: NSSelectorFromString("_downloadImage:"), keyEquivalent: "")
            item.identifier = NSUserInterfaceItemIdentifier(arg == "link" ? "WKMenuItemIdentifierDownloadLinkedFile" : "WKMenuItemIdentifierDownloadImage")
            menu.addItem(item)
            let event = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 100, y: web.bounds.height - 100), modifierFlags: [],
                                           timestamp: 0, windowNumber: c.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            web.configurePageMenu(menu, event: event)
            menu.performActionForItem(at: 0)
            try? await Task.sleep(for: .seconds(3))
            print("IKTEST downloadmenu \(DownloadCenter.shared.items.map { "\($0.name) finished=\($0.finished) failed=\($0.failed)" })")
        case "seedhistory":  // <count> visits to made-up sites, spread over the last 30 days
            let now = Date().timeIntervalSince1970
            state.history = (0..<(Int(arg) ?? 300)).map { i in
                Visit(url: "https://site\(i % 40).example/page/\(i)", title: "Page \(i) on site \(i % 40)",
                      time: UInt64((now - Double(i) * 4300) * 1000))
            }
        case "settingscategory": if let category = SettingsCategory(rawValue: arg) { state.settingsCategory = category }
        case "settingssubpage":  // <category>:<subpage title>
            let p = arg.split(separator: ":", maxSplits: 1).map(String.init)
            if p.count == 2, let category = SettingsCategory(rawValue: p[0]) { state.settingsCategory = category; state.settingsSubpage[category] = p[1] }
        case "downloads": c.toggleDownloads()
        case "overview": c.toggleSidebar()
        case "assistant": state.browserPreferences.pageIntelligence = true; c.chrome.showPageAssistant = arg != "off"
        case "newspace": c.chrome.showNewSpace = arg != "off"
        case "managespaces": c.chrome.showManageSpaces = arg != "off"
        case "viewsat":  // <x>,<y from the window's top>: every view under that point, deepest last (what draws a stray line)
            let n = arg.split(separator: ",").compactMap { Double($0) }
            guard n.count == 2, let frame = c.window?.contentView?.superview, let height = c.window?.contentView?.bounds.height else { break }
            let point = NSPoint(x: n[0], y: height - n[1])
            func visit(_ view: NSView, depth: Int) {
                guard !view.isHidden, view.convert(view.bounds, to: nil).contains(point) else { return }
                print("IKTEST viewsat \(String(repeating: " ", count: depth))\(type(of: view)) \(view.convert(view.bounds, to: nil))")
                view.subviews.forEach { visit($0, depth: depth + 1) }
            }
            visit(frame, depth: 0)
            func dump(_ view: NSView, _ depth: Int) {
                print("IKTEST viewsat list \(String(repeating: " ", count: depth))\(type(of: view)) \(view.frame) layer=\(view.layer.map { "\(type(of: $0))" } ?? "-")")
                if depth < 4 { view.subviews.forEach { dump($0, depth + 1) } }
            }
            if let scroll = SidebarOutlineController.shown(in: c.window)?.outlineView.enclosingScrollView { dump(scroll, 0) }
            for window in NSApp.windows where window !== c.window && window.isVisible && window.frame.contains(c.window!.convertPoint(toScreen: point)) {
                print("IKTEST viewsat window \(type(of: window)) level=\(window.level.rawValue) \(window.frame)")
            }
        case "pointerdrag":  // <x1>,<y1>,<x2>,<y2>[,hold] in window points from the top-left: a synthetic press, drag and
            // release (the person's pointer never moves; hold keeps it pressed for a windowshot, until pointerup)
            let hold = arg.hasSuffix(",hold")
            let n = arg.split(separator: ",").compactMap { Double($0) }
            guard n.count == 4, let window = c.window, let height = window.contentView?.bounds.height else { break }
            // Timestamps in the order the events happen, though the press is sent last.
            let start = ProcessInfo.processInfo.systemUptime
            func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double, at time: Double = 0) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: height - y), modifierFlags: [],
                                   timestamp: start + time, windowNumber: window.windowNumber, context: nil,
                                   eventNumber: 0, clickCount: 1, pressure: 1)
            }
            // The drag and release go in the queue first: a press tracks the pointer by reading them from there.
            let steps = 12
            for step in 1...steps {
                let t = Double(step) / Double(steps)
                if let moved = mouse(.leftMouseDragged, n[0] + (n[2] - n[0]) * t, n[1] + (n[3] - n[1]) * t, at: 0.02 * Double(step)) { NSApp.postEvent(moved, atStart: false) }
            }
            if !hold, let up = mouse(.leftMouseUp, n[2], n[3], at: 0.02 * Double(steps + 1)) { NSApp.postEvent(up, atStart: false) }
            if let frame = window.contentView?.superview, let down = mouse(.leftMouseDown, n[0], n[1]) {
                var chain: [String] = []
                var view = frame.hitTest(frame.convert(down.locationInWindow, from: nil))
                while let hit = view, chain.count < 4 { chain.append("\(type(of: hit))"); view = hit.superview }
                print("IKTEST pointerdrag hit=\(chain.joined(separator: " < "))")
                window.sendEvent(down)
            }
            try? await Task.sleep(for: .milliseconds(600))
            print("IKTEST pointerdrag bottom=\(state.chromeLayout.sidebarBottom.map(\.rawValue)) manage=\(c.chrome.showManageSpaces) spaces=\(state.spaces.map(\.name).joined(separator: ",")) active=\(state.activeSpace.name)")
        case "pointerup":  // <x>,<y>: lets go of a pointerdrag held with hold
            let n = arg.split(separator: ",").compactMap { Double($0) }
            guard n.count == 2, let window = c.window, let height = window.contentView?.bounds.height,
                  let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: n[0], y: height - n[1]), modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { break }
            window.sendEvent(up)
            try? await Task.sleep(for: .milliseconds(400))
            print("IKTEST pointerup bottom=\(state.chromeLayout.sidebarBottom.map(\.rawValue))")
        case "editspace": c.chrome.editSpaceID = arg == "off" ? nil : state.activeSpaceID  // Edit Space for the active Space
        case "groupeditor": c.chrome.editFolderID = arg == "off" ? nil : state.spaceFolders.first?.id
        case "hover":  // <loose tab number>: shows the hover card beside the sidebar, as resting on that tab would
            if let tab = state.looseTabs[safe: (Int(arg) ?? 1) - 1], let content = c.window?.contentView {
                c.chrome.hoverTabAnchor = CGRect(x: 20, y: content.bounds.height - 260, width: CGFloat(state.sidebarWidth) - 20, height: 34)
                c.chrome.hoverImage = await c.previewImage(tab.id)
                c.chrome.hoverTabID = tab.id
            }
        case "legacyshortcuts":  // <comma-separated rows>: an older profile's shortcut rows, converted as at launch
            state.browserPreferences.sidebarShortcuts = true
            state.browserPreferences.sidebarShortcutItems = arg.isEmpty ? nil : arg.split(separator: ",").map(String.init)
            state.convertSidebarShortcuts()
        case "labelstyle": if let style = GroupLabelStyle(rawValue: arg) { state.groupLabelStyle = style }
        case "sidebarfull": state.browserPreferences.sidebarCompact = nil; state.sidebarVisible = true
        case "sidebarwidth": if let width = Double(arg) { state.sidebarWidth = min(420, max(200, width)) }  // points, 200–420
        case "addressabove": state.browserPreferences.addressAbovePage = arg == "off" ? nil : true  // on | off
        case "newtabmode": if let mode = NewTabMode(rawValue: arg) { state.newTabMode = mode }  // home | commandBar | …
        case "renders":  // <tabs>: how many view bodies a drag's start and end re-run, with that many tabs open
            let made = (0..<(Int(arg) ?? 30)).compactMap { state.newTab(url: "about:blank#renders\($0)", select: false) }
            try? await Task.sleep(for: .seconds(1))
            func measure(_ label: String, _ change: () -> Void) async {
                RenderProbe.counts = [:]
                change()
                try? await Task.sleep(for: .milliseconds(500))
                print("IKTEST renders \(label) \(RenderProbe.counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))")
            }
            await measure("drag start") { c.chrome.draggingTabID = made.first?.id }
            await measure("drag end") { c.chrome.draggingTabID = nil }
            for tab in made { state.closeTab(tab.id) }
        case "scrollinsets":  // every sidebar list's frame (window coordinates), content insets and scroll offset
            func walk(_ view: NSView) {
                if let scroll = view as? ListScrollView {
                    let frame = scroll.convert(scroll.bounds, to: nil)
                    print("IKTEST scrollinsets frame=\(frame) insets=\(scroll.contentInsets.top),\(scroll.contentInsets.bottom) offset=\(scroll.contentView.bounds.origin.y) doc=\(scroll.documentView?.frame.height ?? 0)")
                }
                view.subviews.forEach(walk)
            }
            if let root = c.window?.contentView { walk(root) }
        case "railsections":  // hide | show: the rail's pinned tabs and groups, as its line's click does
            withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .ikago) {
                state.setRailPinsHidden(arg == "hide")
                state.setSpaceGroupsHidden(arg == "hide")
            }
        case "pinsome":  // <n>: pins the Space's first n loose tabs into the essentials grid
            for tab in state.looseTabs.prefix(Int(arg) ?? 4) { state.movePin(tab.id, intoGrid: true) }
        case "groupamong":  // <name>: a group of the Space's last two loose tabs, placed after the first loose tab
            let folder = state.createFolder(named: arg.isEmpty ? "Research" : arg)
            for tab in state.looseTabs.suffix(2) { state.moveToFolder(tab.id, folderID: folder.id) }
            state.setFolderTag(folder.id, to: .blue)
            state.placeFolderAmongTabs(folder.id, relativeTo: state.looseTabs.first?.id, after: true)
        case "homebg":  // color:<hex> | image:<path> | preset:<name> | blur | plain: Ikago Home's background (screenshots)
            let parts = arg.split(separator: ":", maxSplits: 1).map(String.init)
            switch parts.first {
            case "color": state.browserPreferences.homeBackgroundColor = UInt32(parts.last ?? "", radix: 16); state.browserPreferences.homeBackgroundImage = nil
            case "image": if HomeBackground.save(from: URL(fileURLWithPath: parts.last ?? "")) { state.browserPreferences.homeBackgroundImage = true }
            case "blur": state.browserPreferences.homeBackgroundBlur = true
            case "preset":
                state.browserPreferences.homeBackgroundPreset = parts.last; state.browserPreferences.homeBackgroundColor = nil
                let preset = parts.last.flatMap(HomeBackground.Preset.init(rawValue:))
                print("IKTEST homebg preset=\(parts.last ?? "") size=\(preset?.image?.size ?? .zero)")
            default: state.browserPreferences.homeBackgroundColor = nil; state.browserPreferences.homeBackgroundImage = nil; state.browserPreferences.homeBackgroundBlur = nil
                state.browserPreferences.homeBackgroundPreset = nil; HomeBackground.remove()
            }
            print("IKTEST homebg \(arg) image=\(HomeBackground.image != nil)")
        case "homephoto":  // on | off: Ikago Home's photo of the day; on waits (up to a minute) until the picture is decoded
            HomePhoto.shared.setEnabled(arg != "off", in: state)
            for _ in 0..<600 where arg != "off" && HomePhoto.shared.image == nil { try? await Task.sleep(for: .milliseconds(100)) }
            let image = HomePhoto.shared.image
            print("IKTEST homephoto \(arg) image=\(image.map { "\(Int($0.size.width))x\(Int($0.size.height))" } ?? "none") credit=\(HomePhoto.shared.credit?.artist ?? "-")")
        case "railclick":  // <layout name>: a real click at the middle of a recorded rail control; prints what it hit
            if let frame = LayoutChecks.frames[arg], let window = c.window, let content = window.contentView {
                let point = content.convert(NSPoint(x: frame.midX, y: content.isFlipped ? frame.midY : content.bounds.height - frame.midY), to: nil)
                var chain: [String] = []
                var v = window.contentView?.superview?.hitTest(window.contentView!.superview!.convert(point, from: nil))
                while let view = v, chain.count < 6 { chain.append(String(describing: type(of: view))); v = view.superview }
                print("IKTEST railclick \(arg) at=\(point) hit=\(chain.joined(separator: " < "))")
                for type: NSEvent.EventType in [.mouseMoved, .leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        window.sendEvent(event)
                    }
                    try? await Task.sleep(for: .milliseconds(120))
                }
                try? await Task.sleep(for: .milliseconds(500))
                print("IKTEST railclick after compact=\(state.browserPreferences.sidebarCompact == true) visible=\(state.sidebarVisible)")
            } else { print("IKTEST railclick none \(LayoutChecks.frames.keys.filter { $0.hasPrefix("rail") })") }
        case "menukeys":  // every menu item with a key equivalent: title, key, modifiers
            func visit(_ menu: NSMenu, _ path: String) {
                for item in menu.items {
                    if let sub = item.submenu { visit(sub, path + "/" + item.title); continue }
                    if !item.keyEquivalent.isEmpty || item.title.contains("Dictation") || item.title.contains("Emoji") {
                        print("IKTEST menukeys \(path)/\(item.title) key='\(item.keyEquivalent)' mask=\(item.keyEquivalentModifierMask.rawValue) action=\(item.action.map(NSStringFromSelector) ?? "-")")
                    }
                }
            }
            NSApp.mainMenu.map { visit($0, "") }
        case "rowclick":  // <n>: a real click on the n-th loose tab's sidebar row; prints the active tab before and after
            let loose = state.looseTabs
            if let target = loose.dropFirst(Int(arg) ?? 0).first, let frame = LayoutChecks.frames["sidebar-tab-\(target.id)"],
               let window = c.window, let content = window.contentView {
                let point = content.convert(NSPoint(x: frame.minX + 40, y: content.isFlipped ? frame.midY : content.bounds.height - frame.midY), to: nil)
                let before = state.activeTabID
                if let frameView = window.contentView?.superview {
                    var chain: [String] = []
                    var v = frameView.hitTest(frameView.convert(point, from: nil))
                    while let view = v, chain.count < 5 { chain.append(String(describing: type(of: view))); v = view.superview }
                    print("IKTEST rowclick frame=\(frame) hit=\(chain.joined(separator: " < "))")
                }
                // The release goes in the queue first: a list's mouse-down tracks the press until it reads the release there.
                func mouse(_ type: NSEvent.EventType) -> NSEvent? {
                    NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                }
                if let up = mouse(.leftMouseUp) { NSApp.postEvent(up, atStart: false) }
                if let down = mouse(.leftMouseDown) { window.sendEvent(down) }
                try? await Task.sleep(for: .milliseconds(300))
                print("IKTEST rowclick target=\(target.id == state.activeTabID) changed=\(before != state.activeTabID)")
            } else { print("IKTEST rowclick none") }
        case "liftimage":  // <row>,<path>: saves the picture a drag of the sidebar list's row at that index lifts
            let parts = arg.split(separator: ",", maxSplits: 1).map(String.init)
            if parts.count == 2, let row = Int(parts[0]), let image = SidebarOutlineController.shown(in: c.window)?.liftedImage(row: row),
               let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: parts[1]))
                print("IKTEST liftimage saved row=\(row) id=\((SidebarOutlineController.shown(in: c.window)?.outlineView.item(atRow: row) as? OutlineNode)?.id ?? "") size=\(image.size)")
            } else { print("IKTEST liftimage none") }
        case "railstyle":  // expand | magnify | off: the icon sidebar, with that hover effect
            state.browserPreferences.sidebarCompact = true; state.sidebarVisible = true
            state.browserPreferences.railHoverEffect = RailHoverEffect(rawValue: arg)
        case "sidebartoptabs": state.browserPreferences.sidebarTopTabs = arg == "on" ? true : nil
        case "sidebartranslucency": state.browserPreferences.translucentSidebar = arg == "on"
        case "glasscensus":  // the window's Liquid Glass layers: class, and where each is
            var list: [String] = []
            func walk(_ layer: CALayer, in root: CALayer) {
                let name = String(describing: type(of: layer))
                if ["glass", "backdrop", "material", "lens"].contains(where: { name.localizedCaseInsensitiveContains($0) }) {
                    list.append("\(name) frame=\(layer.convert(layer.bounds, to: root).integral) hidden=\(layer.isHidden) opacity=\(layer.opacity)")
                }
                for sub in layer.sublayers ?? [] { walk(sub, in: root) }
            }
            if arg.hasPrefix("overlay-") {
                for child in c.window?.childWindows ?? [] where child.isVisible && child.alphaValue > 0 {
                    if let root = child.contentView?.layer { walk(root, in: root) }
                }
            } else if let root = c.window?.contentView?.layer { walk(root, in: root) }
            print("IKTEST glasscensus \(arg) count=\(list.count)")
            for line in list.sorted() { print("IKTEST glasscensus   \(line)") }
        case "glass": state.glassLevel = GlassLevel.allCases.first { $0.name.lowercased() == arg } ?? .everywhere  // off|tabs|controls|sidebar|everywhere (on: everywhere)
        case "startup":  // <continueSession|newTab|pages>[|<page>,<page>…]: On Startup's choice and pages
            let parts = arg.split(separator: "|", maxSplits: 1).map(String.init)
            state.browserPreferences.onStartup = StartupBehavior(rawValue: parts[0])
            if parts.count > 1 { state.browserPreferences.startupPages = parts[1].split(separator: ",").map(String.init) }
        case "addressbuttons":  // <reload|site>:<on|off>
            let p = arg.split(separator: ":").map(String.init)
            let item: ChromeItem? = p.first == "reload" ? .reload : p.first == "site" ? .siteInfo : nil
            if let item {
                if p.last == "on" { state.chromeLayout.place(item, in: .address) } else { state.chromeLayout.remove(item, from: [.address]) }
            }
        case "chrome":  // place:<item>:<zone>[:<before>] | remove:<item>:top|side | reset
            let p = arg.split(separator: ":").map(String.init)
            if p.first == "reset" { state.chromeLayout = ChromeLayout() }
            if p.first == "place", p.count >= 3, let item = ChromeItem(rawValue: p[1]), let zone = ChromeZone(rawValue: p[2]) {
                state.chromeLayout.place(item, in: zone, before: p.count > 3 ? ChromeItem(rawValue: p[3]) : nil)
            }
            if p.first == "remove", p.count >= 2, let item = ChromeItem(rawValue: p[1]) { state.chromeLayout.remove(item) }
            print("IKTEST chrome \(state.chromeLayout.sidebarTop.map(\.rawValue)) \(state.chromeLayout.sidebarBottom.map(\.rawValue))")
        case "newtabfocus": state.focusAddressBarOnNewTab = arg == "on"
        case "newtab": c.newTab()
        case "homepage": state.homepage = arg
        case "homegreeting":  // greeting,below,quote,nosections,noname,name=Alex (any of them) | off: Ikago Home's greeting, quote and sections (screenshots)
            let parts = Set(arg.split(separator: ",").map(String.init))
            state.browserPreferences.homeGreeting = parts.contains("greeting") ? true : nil
            state.browserPreferences.homeGreetingBelow = parts.contains("below") ? true : nil
            state.browserPreferences.homeGreetingHidesName = parts.contains("noname") ? true : nil
            state.browserPreferences.homeGreetingName = parts.first { $0.hasPrefix("name=") }.map { String($0.dropFirst("name=".count)) }
            state.browserPreferences.homeQuote = parts.contains("quote") ? true : nil
            state.browserPreferences.homeShowsFavorites = parts.contains("nosections") ? false : nil
            state.browserPreferences.homeShowsFrequent = parts.contains("nosections") ? false : nil
        case "homecustomize":  // on | off: open or close Ikago Home's Customize panel (screenshots)
            NotificationCenter.default.post(name: .ikagoHomeCustomize, object: arg != "off")
        case "greetingnameprompt":  // legacy greeting name editor, left open (screenshots); prints the field it opened with
            if let window = c.window { Task { await HomeGreeting.askName(in: window, state: state) } }
            try? await Task.sleep(for: .seconds(0.3))
            print("IKTEST greetingnameprompt open=\(c.chrome.textPrompt != nil) title=\(c.chrome.textPrompt?.title ?? "-") text=\(c.chrome.textPrompt?.text ?? "-") limit=\(c.chrome.textPrompt?.limit ?? 0)")
        case "separate": if let id = state.activeTabID { state.separate(id) }
        case "unsplitall": state.splits = []
        case "panes":  // each visible pane's size, in pane order
            print("IKTEST panes layout=\(state.splitLayout) " + state.visibleTabIDs.map { id in
                c.content.controller(for: id).map { NSStringFromSize($0.hostView.frame.size) } ?? "-" }.joined(separator: " "))
        case "address": c.showCommandPalette(newTab: false)
        case "dropedge":  // <tab number in sidebar>:<left|right|top|bottom>
            let parts = arg.split(separator: ":").map(String.init)
            let edges: [String: SplitEdge] = ["left": .left, "right": .right, "top": .top, "bottom": .bottom]
            if parts.count == 2, let tab = state.sidebarOrder[safe: (Int(parts[0]) ?? 1) - 1], let edge = edges[parts[1]] {
                state.splitWithDropped(tab.id, edge: edge)
            }
        case "groupcolors":  // colors every group of the Space in turn (blue, green, purple, orange…), for pill screenshots
            for (index, folder) in state.spaceFolders.enumerated() { state.setFolderTag(folder.id, to: [.blue, .green, .purple, .orange, .red][index % 5]) }
        case "groupedge": state.groupsShowColorEdge = arg != "off"  // on | off: the color pill's bar along its leading edge
        case "foldercolor": if let f = state.spaceFolders.first { state.setFolderTag(f.id, to: FolderTag(rawValue: arg)) }
        case "groupstyle": if let style = GroupLabelStyle(rawValue: arg) { withAnimation(.ikago) { state.groupLabelStyle = style } }
        case "bookmarkbar": state.showsBookmarksBar = arg != "off"
        case "bookmarkdrawer": state.sidebarBookmarksExpanded = arg != "off"
        case "addressstyle": if let s = AddressStyle(rawValue: arg) { state.addressStyle = s }
        case "inspector":
            c.toggleDevTools(nil)
            try? await Task.sleep(for: .seconds(1.5))
            print("IKTEST inspector visible=\(c.activeController?.page?.isInspectorVisible ?? false) extras=\((c.activeController?.page as? WebKitTab)?.webView.configuration.preferences.value(forKey: "developerExtrasEnabled") ?? "nil")")
        case "responder": print("IKTEST responder \(c.window?.firstResponder.map { "\(type(of: $0))" } ?? "nil") query='\(c.palette.query)'")
        case "inline": print("IKTEST inline \(c.chrome.inlineAddress) palette=\(c.chrome.showPalette) query=\(c.palette.query)")
        case "space":  // name|symbol|isolated
            let p = arg.split(separator: "|").map(String.init)
            state.createSpace(name: p[0], symbol: p.count > 1 ? p[1] : "star", isolated: p.count > 2 && p[2] == "1")
        case "hidesections":  // pins,groups | off: hide the Space's pinned tabs and groups, as the rail's handle does
            let parts = Set(arg.split(separator: ","))
            state.setRailPinsHidden(parts.contains("pins"))
            state.setSpaceGroupsHidden(parts.contains("groups"))
        case "essentials": state.browserPreferences.showPinnedGrid = arg == "off" ? false : nil  // on | off
        case "newtabrow": state.chromeLayout.sidebarShowsNewTab = arg != "off"  // on | off: New Tab under the sidebar's line
        case "toprow":  // <item>,<item>…|<item>…: the sidebar's top row, beside the traffic lights | at its end, by ChromeItem name
            let sides = arg.split(separator: "|", omittingEmptySubsequences: false).map { $0.split(separator: ",").compactMap { ChromeItem(rawValue: String($0)) } }
            state.chromeLayout.sidebarTopLeading = sides.first ?? []
            state.chromeLayout.sidebarTop = sides.count > 1 ? sides[1] : []
        case "bottomrow":  // <item>,<item>…: the full sidebar's bottom row, by ChromeItem name
            state.chromeLayout.sidebarBottom = arg.split(separator: ",").compactMap { ChromeItem(rawValue: String($0)) }
        case "railbuttons":  // <item>,<item>…: the icons-only sidebar's foot buttons (Customize), by ChromeItem name
            state.chromeLayout.rail = arg.split(separator: ",").compactMap { ChromeItem(rawValue: String($0)) }
        case "swipehold":  // <share>|off: a Space swipe held part of the way (-0.4: 40% toward the next Space), for a windowshot
            let swipe = c.chrome.spaceSwipe
            if arg == "off" { swipe.cancel() } else if swipe.begin(width: CGFloat(state.sidebarWidth)) { swipe.track(share: CGFloat(Double(arg) ?? -0.4)) }
        case "switchspace": if let i = Int(arg), state.spaces.indices.contains(i - 1) { state.switchSpace(state.spaces[i - 1].id) }
        case "addspaces":  // <count>: that many more Spaces, for a row of Space dots too long for the sidebar
            let symbols = ["star", "leaf", "flame", "book", "music.note", "cart", "briefcase", "house", "airplane", "gamecontroller"]
            for index in 0..<min(max(Int(arg) ?? 0, 0), 30) {
                _ = state.createSpace(name: "Space \(index + 2)", symbol: symbols[index % symbols.count], isolated: false)
            }
        case "spacescollapsed": state.spacesCollapsed = arg != "off"  // on | off: the Space dots' other Spaces as small dots
        case "deletespace": if let i = Int(arg), state.spaces.indices.contains(i - 1) { state.deleteSpace(state.spaces[i - 1].id) }
        case "groupdemo":  // groups for screenshots: Work (blue, open, a symbol), Reading (orange, collapsed, a symbol), Old (green, hidden), loose tabs
            func group(_ name: String, _ tag: FolderTag, _ pages: [String]) -> TabFolder {
                let folder = state.createFolder(named: name)
                state.setFolderTag(folder.id, to: tag)
                for page in pages { _ = state.newTab(url: "https://example.com/?\(page)", select: false, folderID: folder.id) }
                return folder
            }
            let work = group("Work", .blue, ["mail", "docs", "plan"])
            state.setFolderIcon(work.id, to: "chevron.left.forwardslash.chevron.right")
            let reading = group("Reading", .orange, ["news", "blog"])
            state.setFolderIcon(reading.id, to: "graduationcap.fill")
            state.toggleFolder(reading.id)
            let old = group("Old", .green, ["archive", "notes"])
            for page in ["one", "two", "three"] { _ = state.newTab(url: "https://example.com/?\(page)", select: false) }
            c.hideGroup(old.id)
            if let first = state.tabs(in: state.folders.first { $0.name == "Work" }!).dropFirst().first { state.select(first.id) }
        case "togglegroup":  // <name>: collapse or expand that group, as a click on its chip or header
            if let folder = state.folders.first(where: { $0.name == arg }) { state.toggleFolder(folder.id) }
        case "showgroup":  // <name>: Tab ▸ Show Hidden Group for that group
            guard let folder = state.folders.first(where: { $0.name == arg }) else { break }
            state.reopenFolder(folder.id)
            var seen = Set<String>()
            let row = TopRowEntry.row(state: state, seen: &seen).map(\.id)
            let shown = state.tabs(inSubtree: folder).filter { row.contains($0.id) }.count
            print("IKTEST showgroup open=\(state.folders.first { $0.id == folder.id }?.isOpen == true) shown=\(shown)")
        case "chipprobe":  // <seconds>: prints the Work chip's screen point (for a posted click), then whether it collapsed
            guard let work = state.folders.first(where: { $0.name == "Work" }), let w = c.window, let content = w.contentView,
                  let f = LayoutChecks.frames["top-chip-\(work.id)"] else { print("IKTEST chip none"); break }
            let p = w.convertPoint(toScreen: content.convert(NSPoint(x: f.midX, y: content.isFlipped ? f.midY : content.bounds.height - f.midY), to: nil))
            NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
            print("IKTEST chip at \(Int(p.x)),\(Int(NSScreen.screens[0].frame.height - p.y)) open=\(work.isOpen)"); fflush(stdout)
            try? await Task.sleep(for: .seconds(Double(arg) ?? 5))
            print("IKTEST chipafter open=\(state.folders.first { $0.id == work.id }?.isOpen ?? false)")
        case "overlayactive": RailOverlayPanel.looksActiveForChecks = arg != "off"  // Magnify's islands drawn as in an active window
        case "railhover": state.browserPreferences.railHoverEffect = RailHoverEffect(rawValue: arg)  // magnify | expand | off
        case "savepage": c.chrome.showSavePage = arg != "off"  // Save Page's choices
        case "printcard":  // off | save | [landscape+a4+headers+nobackgrounds+scale=75+pages=1-2]: the Print & Save card
            if arg == "off" { c.chrome.showPrintPage = false; c.chrome.showSavePage = false; break }
            if arg == "save" { c.savePageAs(nil); break }
            var options = PrintOptions()
            for word in arg.split(separator: "+").map(String.init) {
                if word == "landscape" { options.layout.landscape = true }
                else if word == "headers" { options.headersAndFooters = true }
                else if word == "nobackgrounds" { options.layout.backgrounds = false }
                else if word.hasPrefix("scale="), let percent = Int(word.dropFirst(6)) { options.layout.scalePercent = percent }
                else if word.hasPrefix("pages=") { options.pages = String(word.dropFirst(6)) }
                else if let paper = PrintPaper(rawValue: word) { options.layout.paper = paper }
            }
            PrintPageSheet.lastOptions = options
            if c.chrome.showPrintPage { c.chrome.showPrintPage = false; try? await Task.sleep(for: .milliseconds(500)) }  // a new card takes the choices
            c.printCurrentPage(nil)
        case "agent":  // on | off: agent access; prints the test token and address
            state.browserPreferences.agentAccess = arg == "on" ? true : nil
            BrowserSecurity.shared.apply(state.browserPreferences)
            AgentServer.shared.update()
            for _ in 0..<50 where arg == "on" && AgentServer.shared.endpoint == nil { try? await Task.sleep(for: .milliseconds(50)) }
            if arg == "on" { print("IKTEST agent token \(AgentCredentials.token) endpoint \(AgentServer.shared.endpoint ?? "none")") }
        case "agenthome":  // [claude,claudecode,codex]: fake installed agents in the temporary home (never the real one)
            let wanted = arg.lowercased().split(separator: ",").map(String.init)
            AgentConnectionChecks.makeHome(AgentConnections.Client.allCases.filter { wanted.isEmpty || wanted.contains($0.rawValue.lowercased()) })
        case "agentconnect", "agentdisconnect":  // <claude|claudecode|codex>: one-click Connect or Disconnect in that home
            guard let client = AgentConnections.Client.allCases.first(where: { $0.rawValue.lowercased() == arg.lowercased() }) else { break }
            if parts[0] == "agentconnect" { AgentConnections.shared.connect(client) } else { AgentConnections.shared.disconnect(client) }
        case "agentconfigs": AgentConnectionChecks.printConfigs()  // the temporary home's agent files, token hidden
        case "hitat":  // x,y in window points from the top-left: which view takes the click there
            let parts = arg.split(separator: ",").compactMap { Double($0) }
            if parts.count == 2, let view = c.window?.contentView {
                let hit = view.hitTest(NSPoint(x: parts[0], y: view.bounds.height - parts[1]))
                print("IKTEST hitat \(arg) \(hit.map { String(describing: type(of: $0)) } ?? "nil")")
            }
        case "hitmap":  // x0,y0,x1,y1,step in window points from the top-left: a map of what takes a press (D drags the window)
            let v = arg.split(separator: ",").compactMap { Double($0) }
            if v.count == 5, v[4] > 0, let view = c.window?.contentView {
                var y = v[1]
                while y <= v[3] {
                    var line = ""
                    var x = v[0]
                    while x <= v[2] {
                        let hit = view.hitTest(NSPoint(x: x, y: view.bounds.height - y))
                        let name = hit.map { String(describing: type(of: $0)) } ?? ""
                        // t: the sidebar list's empty space (a press there moves the window), T: one of its rows.
                        if let table = hit as? SidebarOutlineTable {
                            line += table.row(at: table.convert(NSPoint(x: x, y: view.bounds.height - y), from: view)) < 0 ? "t" : "T"
                            x += v[4]
                            continue
                        }
                        line += name == "DragView" ? "D" : name.hasPrefix("NSHostingView") ? "H" : name.isEmpty ? "-" : "?"
                        x += v[4]
                    }
                    print("IKTEST hitmap y=\(Int(y)) \(line)")
                    y += v[4]
                }
            }
        case "tabsaddress": state.browserPreferences.tabsAddressStyle = TabsAddressStyle(rawValue: arg)  // wide | title
        case "pagebarstyle": state.browserPreferences.pageBarStyle = TabsAddressStyle(rawValue: arg)  // wide | title: the bar above the page
        case "edgepeek": state.browserPreferences.sidebarEdgePeek = arg == "off" ? false : nil
        case "pingrid": state.browserPreferences.showPinnedGrid = arg != "off"
        case "essentialshint": state.browserPreferences.hidesEmptyEssentialsHint = arg == "off" ? true : nil  // on | off
        case "scrollsidebar":  // <points>: scrolls the sidebar's list that far down (screenshots)
            if let list = SidebarOutlineController.shown(in: c.window), let clip = list.outlineView.enclosingScrollView?.contentView {
                clip.scroll(to: NSPoint(x: clip.bounds.minX, y: Double(arg) ?? 200))
                list.outlineView.enclosingScrollView?.reflectScrolledClipView(clip)
            }
        case "pinabove":  // the Space's first loose tab, moved above the essentials (screenshots)
            if let tab = state.looseTabs.first { state.moveSidebarRows(state.sidebarRows(dragging: [tab.id]), to: .before("essentials")) }
        case "flashscrollers":  // shows every scroll bar in the window (the sidebar's overlay ones hide at rest), for a windowshot
            func flash(_ view: NSView) {
                if let scroll = view as? NSScrollView { scroll.flashScrollers(); scroll.verticalScroller?.alphaValue = 1 }
                view.subviews.forEach(flash)
            }
            if let root = c.window?.contentView { flash(root) }
            // A web page keeps its scroll bar inside; a small scroll makes WebKit show it.
            if let view = c.activeController?.page?.contentView, let window = c.window,
               let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(arg.isEmpty ? -40 : Int(arg) ?? -40), wheel2: 0, wheel3: 0) {
                let center = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
                let screen = window.convertPoint(toScreen: center)
                cg.location = CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screen.y)
                if let event = NSEvent(cgEvent: cg) { (view.hitTest(view.convert(center, from: nil)) ?? view).scrollWheel(with: event) }
            }
        case "wheel":  // <events>[,<points each>]: scroll-wheel events sent straight to the page's view, as a trackpad
            // sends them (the pointer never moves), one per frame
            let parts = arg.split(separator: ",").compactMap { Int($0) }
            if let view = c.activeController?.page?.contentView, let window = c.window {
                let center = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
                let screen = window.convertPoint(toScreen: center)
                for _ in 0..<(parts.first ?? 60) {
                    guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                           wheel1: Int32(-(parts.count > 1 ? parts[1] : 30)), wheel2: 0, wheel3: 0) else { break }
                    cg.location = CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screen.y)
                    if let event = NSEvent(cgEvent: cg) { (view.hitTest(view.convert(center, from: nil)) ?? view).scrollWheel(with: event) }
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
        case "exportdemo":  // <zip path>: exports this profile's bookmarks and history like Settings ▸ Export
            let zip = BrowserExport.archive(bookmarks: BrowserExport.bookmarksHTML(state.bookmarks, folders: state.bookmarkFolders),
                                            history: BrowserExport.historyJSON(state.history), passwords: nil)
            try? BrowserExport.save(zip, to: URL(fileURLWithPath: arg))
        case "importfile":  // <path>: imports a file the way Import an Exported File does, then prints the report
            await state.importer.importFile(URL(fileURLWithPath: arg), into: state)
            for item in state.importer.report?.items ?? [] { print("IKTEST importreport \(item.kind): \(item.summary)") }
            print("IKTEST importresult \(state.importer.result ?? "-")")
        case "tabrowgroups": state.browserPreferences.tabRowGroups = TabRowGroupOrder(rawValue: arg).flatMap { $0 == .anywhere ? nil : $0 }  // anywhere | start | end
        case "groupplacement": state.browserPreferences.groupPlacement = GroupPlacement(rawValue: arg)  // both | topBar | sidebar
        case "folder": state.createFolder(named: arg, with: state.activeTabID)
        case "nestfolder":  // <child index>:<parent index> among the Space's groups
            let parts = arg.split(separator: ":").compactMap { Int($0) }, f = state.spaceFolders
            if parts.count == 2, f.indices.contains(parts[0]), f.indices.contains(parts[1]) { state.moveFolder(f[parts[0]].id, into: f[parts[1]].id) }
        case "togglefolder": if let f = state.spaceFolders.first { state.toggleFolder(f.id) }
        case "unfolder": if let id = state.activeTabID { state.moveToFolder(id, folderID: nil) }
        case "tospace": if let i = Int(arg), let id = state.activeTabID, state.spaces.indices.contains(i - 1) {
            state.moveTab(id, toSpace: state.spaces[i - 1].id)
        }
        case "droptab": if let tab = state.sidebarOrder[safe: (Int(arg) ?? 1) - 1] { state.splitWithDropped(tab.id, leading: false) }
        case "extstatus": print("IKTEST extstatus \(arg) \(await ExtensionStoreStatus.shared.status(arg))")
        case "extinstall": c.installFromWebStore(arg)  // needs IKAGO_TEST_AUTO_APPROVE=1
        case "extaction":  // click the extension's toolbar button
            ExtensionManager.shared.contexts[arg]?.performAction(for: c.activeController)
        case "popupjs":  // function body in the open extension popup's page (chrome.* available)
            guard let webView = ExtensionManager.shared.presentedPopover?.contentViewController?.view
                .firstSubview(of: WKWebView.self) else { print("IKTEST popupjs no popup"); break }
            do {
                let result = try await webView.callAsyncJavaScript(arg, arguments: [:], in: nil, contentWorld: .page)
                print("IKTEST popupjs \(result.map { "\($0)" } ?? "nil")")
            } catch { print("IKTEST popupjs error \(error)") }
        case "extlist":
            for record in ExtensionManager.shared.records {
                let context = ExtensionManager.shared.contexts[record.id]
                let ext = context?.webExtension
                let errors = ((ext?.errors ?? []) + (context?.errors ?? [])).map(\.localizedDescription)
                print("IKTEST ext \(record.id) name=\(ext?.displayName ?? "-") v=\(ext?.displayVersion ?? "-") " +
                      "mv=\(ext?.manifestVersion ?? 0) loaded=\(context?.isLoaded ?? false) " +
                      "allHosts=\(context?.hasAccessToAllHosts ?? false) popup=\(context?.action(for: nil)?.presentsPopup ?? false) " +
                      "badge='\(context?.action(for: c.activeController)?.badgeText ?? "")' errors=\(errors)")
            }
            print("IKTEST popover shown=\(ExtensionManager.shared.presentedPopover?.isShown ?? false)")
        case "windowsize":
            let size = arg.split(separator: ",").compactMap { Double($0) }
            if size.count == 2 { c.window?.setContentSize(NSSize(width: size[0], height: size[1])) }
        case "backdrop":  // <image path>|off: the image in a window just behind the browser window, so translucent chrome
            // has a desktop to blur (screenshots)
            TestBackdrop.window?.close(); TestBackdrop.window = nil
            if arg != "off", let browser = c.window, let image = NSImage(contentsOfFile: arg) {
                let backdrop = NSWindow(contentRect: browser.frame.insetBy(dx: -240, dy: -240), styleMask: .borderless, backing: .buffered, defer: false)
                backdrop.isReleasedWhenClosed = false
                let view = NSView(); view.wantsLayer = true
                view.layer?.contents = image; view.layer?.contentsGravity = .resizeAspectFill
                backdrop.contentView = view
                backdrop.order(.below, relativeTo: browser.windowNumber)
                TestBackdrop.window = backdrop
                if let screen = browser.screen {  // the window on its own display, top-left origin, for screen captures
                    let f = browser.frame, s = screen.frame
                    print("IKTEST backdrop window=\(Int(f.minX - s.minX)),\(Int(s.maxY - f.maxY)),\(Int(f.width)),\(Int(f.height)) screen=\(Int(s.width))x\(Int(s.height))")
                }
            }
        case "frame":  // window frame in screen coordinates (top-left origin), for synthetic events
            if let w = c.window, let screen = w.screen {
                print("IKTEST frame \(Int(w.frame.minX)) \(Int(screen.frame.maxY - w.frame.maxY)) \(Int(w.frame.width)) \(Int(w.frame.height))")
            }
        case "bookmark": c.bookmarkPage(nil)
        case "seedbookmarks":  // two folders and seven bookmarks on the Bookmarks Bar, for dragging
            for name in ["Work", "Reading"] { state.createBookmarkFolder(named: name) }
            for site in ["apple.com", "github.com", "wikipedia.org", "example.com", "swift.org", "webkit.org"] {
                state.bookmarks.append(Bookmark(url: "https://\(site)/", title: site))
            }
            // A name too long for a tile's two lines.
            state.bookmarks.append(Bookmark(url: "https://duckduckgo.com/", title: "DuckDuckGo - Protection. Privacy. Peace of mind."))
            // seedbookmarks:<n> adds n more, for a list longer than the window.
            for index in 0..<min(Int(arg) ?? 0, 500) { state.bookmarks.append(Bookmark(url: "https://site\(index).example/", title: "Site \(index)")) }
        case "bookmarkorder":  // the Bookmarks Bar's folders and bookmarks, in order
            print("IKTEST bookmarkorder folders=\(state.bookmarkChildren(of: nil).map(\.name)) marks=\(state.bookmarks(in: nil).map(\.title))")
        case "bookmarkdrag":  // <title>,<dx>,<dy>: picks up a bookmark or folder on the page shown and holds it that far away
            let parts = arg.split(separator: ",").map(String.init)
            if let reorder = BookmarkReorder.latest, parts.count == 3, let dx = Double(parts[1]), let dy = Double(parts[2]) {
                let item = state.bookmarkFolders.first { $0.name == parts[0] }.map { BookmarkItem.folder($0.id) }
                    ?? state.bookmarks.first { $0.title == parts[0] }.map { BookmarkItem.bookmark($0.id) }
                if let item, let frame = reorder.frame(of: item) {
                    let start = CGPoint(x: frame.midX, y: frame.midY)
                    reorder.begin(item, at: start)
                    // In small steps, as a pointer moves.
                    for step in 1...10 {
                        reorder.move(to: CGPoint(x: start.x + dx * Double(step) / 10, y: start.y + dy * Double(step) / 10))
                        try? await Task.sleep(for: .milliseconds(16))
                    }
                    print("IKTEST bookmarkdrag \(parts[0]) target=\(reorder.target) dragging=\(reorder.dragging != nil)")
                } else { print("IKTEST bookmarkdrag \(parts[0]) not found") }
            }
        case "bookmarkdrop":  // lets go of the drag `bookmarkdrag` holds
            BookmarkReorder.latest?.end()
        case "pagescroll":
            if let scroll = c.activeController?.hostView.firstSubview(of: NSScrollView.self), let document = scroll.documentView {
                let fraction = min(1, max(0, Double(arg) ?? 0))
                let maximum = max(0, document.bounds.height - scroll.contentView.bounds.height)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: (document.isFlipped ? fraction : 1 - fraction) * maximum))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
        case "importprobe":  // every detected browser profile: what an import reads (counts and notes only, no contents)
            let home = FileManager.default.homeDirectoryForCurrentUser
            for profile in BrowserProfileDiscovery.discover(home: home, installedBrowsers: BrowserProfileDiscovery.installedBrowsers()) {
                let started = Date()
                do {
                    let data = try BrowserProfileImporter.read(profile.directory, kind: profile.kind, decryptWith: nil)
                    let encrypted = data.notes.first { $0.contains("encrypted cookies") } ?? ""
                    print("IKTEST importprobe \(profile.browser) [\(profile.name)] bookmarks=\(data.bookmarks.count) history=\(data.history.count) tabs=\(data.tabs.count) cookies=\(data.cookies.count) access=\(data.accessIssues) \(String(format: "%.1fs", Date().timeIntervalSince(started))) \(encrypted)")
                    for note in data.notes where !note.contains("encrypted cookies") { print("IKTEST importprobe   note: \(note)") }
                } catch { print("IKTEST importprobe \(profile.browser) [\(profile.name)] ERROR \(error.localizedDescription)") }
            }
        case "bookmarksmenu":  // the menu bar's Bookmarks menu as it would open: each item, submenus one level deep
            if let menu = NSApp.mainMenu?.items.first(where: { $0.title == "Bookmarks" })?.submenu {
                BookmarksMenu.shared.update(menu)
                for item in menu.items {
                    print("IKTEST bookmarksmenu \(item.isSeparatorItem ? "—" : item.title)\(item.submenu != nil ? " ▸" : "")")
                    if let sub = item.submenu, sub.delegate === BookmarksMenu.shared {
                        BookmarksMenu.shared.update(sub)
                        for child in sub.items { print("IKTEST bookmarksmenu     \(child.isSeparatorItem ? "—" : child.title)\(child.submenu != nil ? " ▸" : "")") }
                    }
                }
            }
        case "reimportcheck":  // an earlier flat import moves into folders on re-import; importing again adds nothing
            let url = "https://reimport.example/page"
            // Start clean: the test session keeps bookmarks between runs.
            state.bookmarks.removeAll { $0.url.hasPrefix("https://reimport.example") }
            let probeRoots = Set(state.bookmarkFolders.filter { $0.name == "Imported from Probe" }.map(\.id))
            state.bookmarkFolders.removeAll { probeRoots.contains($0.id) || $0.parentID.map(probeRoots.contains) == true
                || ($0.name == "Work" && $0.parentID == nil) }
            let remaining = Set(state.bookmarkFolders.map(\.id))
            state.bookmarkFolders.removeAll { folder in folder.parentID.map { !remaining.contains($0) } ?? false }
            state.bookmarks.append(Bookmark(url: url, title: "Flat"))
            var data = BrowserImportData(bookmarks: [ImportedBookmark(url: url, title: "Flat", folders: ["Bar", "Work"]),
                                                     ImportedBookmark(url: url + "2", title: "New", folders: ["Bar"])])
            data.sourceName = "Probe"
            _ = await state.applyImport(data, selection: ImportSelection(), to: state.activeSpaceID)
            let count1 = state.bookmarks.filter { $0.url.hasPrefix("https://reimport.example") }.count
            let work = state.bookmarkFolders.first { $0.name == "Work" }
            let moved = state.bookmarks.first { $0.url == url }?.folderID == work?.id && work != nil
            _ = await state.applyImport(data, selection: ImportSelection(), to: state.activeSpaceID)
            let count2 = state.bookmarks.filter { $0.url.hasPrefix("https://reimport.example") }.count
            let roots = state.bookmarkFolders.filter { $0.name == "Imported from Probe" }.count
            print("IKTEST reimportcheck \(moved && count1 == 2 && count2 == 2 && roots == 1 ? "PASS" : "FAIL") moved=\(moved) first=\(count1) again=\(count2) roots=\(roots)")
        case "dump": dump(c)
        // Quit from the run loop like a menu does: inside this task the main queue is busy, so
        // `.terminateLater` work (clearing data, flushing cookies) could never finish.
        case "quit": RunLoop.main.perform(inModes: [.default]) { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        default:
            if await !performCheck(parts[0], arg, c) { print("IKTEST unknown action \(action)") }
        }
    }
}
#endif

#if DEBUG
/// The window `backdrop` shows behind the browser window.
@MainActor enum TestBackdrop { static var window: NSWindow? }
#endif
