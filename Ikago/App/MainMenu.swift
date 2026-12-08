import AppKit

/// The app menu bar — the single source of truth for keyboard shortcuts.
@MainActor
enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()
        main.addSubmenu("Ikago") {
            $0.item("About Ikago", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
            if AppUpdates.isAvailable {
                $0.item("Check for Updates…", #selector(AppUpdates.checkForUpdates(_:))).target = AppUpdates.shared
                $0.item("What’s New in Ikago", #selector(BrowserWindowController.showWhatsNew(_:)))
            }
            $0.separator()
            $0.item("Settings…", #selector(BrowserWindowController.showIkagoSettings(_:)), ",")
            $0.separator()
            $0.item("Hide Ikago", #selector(NSApplication.hide(_:)), "h")
            $0.item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
            $0.separator()
            $0.item("Quit Ikago", #selector(NSApplication.terminate(_:)), "q")
        }
        main.addSubmenu("File") {
            $0.item("New Tab", #selector(BrowserWindowController.newTab(_:)), "t")
            $0.item("New Window", #selector(BrowserWindowController.newWindow(_:)), "n")
            $0.item("New Space…", #selector(BrowserWindowController.newSpaceAction(_:)), "n", [.command, .shift])
            $0.item("New Private Window", #selector(BrowserWindowController.newPrivateWindow(_:)), "n", [.command, .option])
            $0.item("Open Location…", #selector(BrowserWindowController.openLocation(_:)), "l")
            // ⇧⌘K by default: ⌘K belongs to many sites (Slack, GitHub, Notion). Changeable in Settings.
            $0.item("Command Bar…", #selector(BrowserWindowController.openCommandBar(_:)), "k", [.command, .shift])
            $0.item("Reopen Closed Tab", #selector(BrowserWindowController.reopenClosedTab(_:)), "t", [.command, .shift])
            $0.separator()
            $0.item("Close Tab", #selector(BrowserWindowController.closeCurrentTab(_:)), "w")
            $0.item("Close Window", #selector(NSWindow.performClose(_:)), "w", [.command, .shift])
            $0.separator()
            $0.item("Add to Applications…", #selector(BrowserWindowController.installWebApp(_:)))
            $0.item("Save Page…", #selector(BrowserWindowController.savePageAs(_:)), "s")
            $0.item("Print…", #selector(BrowserWindowController.printCurrentPage(_:)), "p")
        }
        main.addSubmenu("Edit") {
            $0.item("Undo", Selector(("undo:")), "z")
            $0.item("Redo", Selector(("redo:")), "z", [.command, .shift])
            $0.separator()
            $0.item("Cut", #selector(NSText.cut(_:)), "x")
            $0.item("Copy", #selector(NSText.copy(_:)), "c")
            $0.item("Paste", #selector(NSText.paste(_:)), "v")
            $0.item("Select All", #selector(NSText.selectAll(_:)), "a")
            $0.separator()
            $0.item("Copy Page Address", #selector(BrowserWindowController.copyPageAddress(_:)), "c", [.command, .shift])
            $0.item("Find…", #selector(BrowserWindowController.findInPage(_:)), "f")
            $0.item("Find Next", #selector(BrowserWindowController.findNextMatch(_:)), "g")
            $0.item("Find Previous", #selector(BrowserWindowController.findPreviousMatch(_:)), "g", [.command, .shift])
        }
        main.addSubmenu("View") {
            $0.item("Show Reader", #selector(BrowserWindowController.toggleReader(_:)), "r", [.command, .option])
            $0.item("Translate Page", #selector(BrowserWindowController.translatePage(_:)))
            $0.item("Ask This Page", #selector(BrowserWindowController.askThisPage(_:)))
            $0.item("Hide Sidebar", #selector(BrowserWindowController.toggleIkagoSidebar(_:)), "s", [.command, .shift])
            $0.item("Compact Sidebar", #selector(BrowserWindowController.toggleCompactSidebar(_:)), "s", [.command, .control])
            $0.separator()
            $0.item("Reload Page", #selector(BrowserWindowController.reloadPage(_:)), "r")
            $0.item("Stop Loading", #selector(BrowserWindowController.stopLoadingPage(_:)), ".")
            $0.item("Hard Reload", #selector(BrowserWindowController.hardReloadPage(_:)), "r", [.command, .shift])
            $0.separator()
            $0.item("Zoom In", #selector(BrowserWindowController.zoomInPage(_:)), "+")
            $0.item("Zoom Out", #selector(BrowserWindowController.zoomOutPage(_:)), "-")
            $0.item("Actual Size", #selector(BrowserWindowController.resetPageZoom(_:)), "0")
            $0.separator()
            $0.item("Split View", #selector(BrowserWindowController.splitView(_:)), "d", [.command, .shift])
            $0.item("Rotate Split", #selector(BrowserWindowController.toggleSplitOrientation(_:)), "d", [.command, .option])
            $0.item("Separate Tabs", #selector(BrowserWindowController.unsplitView(_:)))
            $0.separator()
            $0.addSubmenu("Appearance") { menu in
                for (index, mode) in ColorMode.allCases.enumerated() {
                    menu.item(mode.name, #selector(BrowserWindowController.selectColorMode(_:))).tag = index
                }
            }
            $0.separator()
            $0.item("Developer Tools", #selector(BrowserWindowController.toggleDevTools(_:)), "i", [.command, .option])
            $0.item("View Source", #selector(BrowserWindowController.viewPageSource(_:)), "u", [.command, .option])
            $0.item("Performance Stats", #selector(BrowserWindowController.togglePerformanceStats(_:)))
            $0.item("Performance", #selector(BrowserWindowController.showPerformance(_:)))
            $0.item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
        }
        main.addSubmenu("History") {
            $0.item("Back", #selector(BrowserWindowController.navigateBack(_:)), "[")
            $0.item("Forward", #selector(BrowserWindowController.navigateForward(_:)), "]")
            $0.separator()
            $0.item("Show All History", #selector(BrowserWindowController.showHistory(_:)), "y")
            $0.item("Clear Browsing Data…", #selector(BrowserWindowController.clearBrowsingHistory(_:)), "\u{8}", [.command, .shift])
            $0.item("Downloads", #selector(BrowserWindowController.showDownloads(_:)), "j", [.command, .shift])
        }
        let bookmarks = main.addSubmenu("Bookmarks") {
            $0.item("Show Bookmarks Bar", #selector(BrowserWindowController.toggleBookmarksBar(_:)), "b", [.command, .shift])
            $0.separator()
            $0.item("Bookmark This Page", #selector(BrowserWindowController.bookmarkPage(_:)), "d")
            $0.item("Show Bookmarks", #selector(BrowserWindowController.showBookmarks(_:)), "b", [.command, .option])
            $0.separator()
            $0.item("Add to Reading List", #selector(BrowserWindowController.addToReadingList(_:)), "d", [.command, .option, .shift])
            $0.item("Show Reading List", #selector(BrowserWindowController.showReadingList(_:)), "l", [.command, .control])
        }
        bookmarks.delegate = BookmarksMenu.shared  // the bookmarks themselves follow, rebuilt on update
        // Notes have a menu of their own, beside Bookmarks: they are things kept, not pages visited.
        main.addSubmenu("Notes") {
            $0.item("Quick Note", #selector(BrowserWindowController.showQuickNote(_:)), "j", [.command, .control])
            $0.item("Stick Note on This Site", #selector(BrowserWindowController.stickNoteOnSite(_:)), "j", [.command, .option, .shift])
            $0.separator()
            $0.item("Show All Notes", #selector(BrowserWindowController.showNotes(_:)), "j", [.command, .option])
        }
        main.addSubmenu("Tab") {
            $0.item("Next Tab", #selector(BrowserWindowController.nextTab(_:)), "\t", [.control])
            $0.item("Previous Tab", #selector(BrowserWindowController.previousTab(_:)), "\t", [.control, .shift])
            $0.item("Next Tab", #selector(BrowserWindowController.nextTab(_:)), "}", [.command])
            $0.item("Previous Tab", #selector(BrowserWindowController.previousTab(_:)), "{", [.command])
            $0.separator()
            $0.item("Next Space", #selector(BrowserWindowController.nextSpace(_:)), "]", [.command, .control])
            $0.item("Previous Space", #selector(BrowserWindowController.previousSpace(_:)), "[", [.command, .control])
            $0.item("Manage Spaces…", #selector(BrowserWindowController.manageSpacesAction(_:)))
            $0.separator()
            $0.item("New Live Folder…", #selector(BrowserWindowController.newLiveFolderAction(_:)))
            let groups = $0.addSubmenu("Show Hidden Group") { _ in }
            groups.delegate = ClosedGroupsMenu.shared
            $0.separator()
            $0.item("Pin Tab", #selector(BrowserWindowController.togglePinTab(_:)))
            $0.item("Add to Chats", #selector(BrowserWindowController.toggleChatTab(_:)))
            $0.item("Hide Chats Section", #selector(BrowserWindowController.toggleChatsSection(_:)))
            $0.item("Mute Tab", #selector(BrowserWindowController.toggleMuteTab(_:)), "m", [.command, .control])
            $0.item("Move to New Window", #selector(BrowserWindowController.moveTabToNewWindow(_:)))
            $0.separator()
            for n in 1...9 {
                $0.item(n == 9 ? "Last Tab" : "Tab \(n)", #selector(BrowserWindowController.selectTabByNumber(_:)), "\(n)").tag = n
            }
        }
        let window = main.addSubmenu("Window") {
            $0.item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
            $0.item("Zoom", #selector(NSWindow.performZoom(_:)))
            // macOS adds Fill, Center, Move & Resize and the open windows here, as in every Mac app.
            $0.separator()
            $0.item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))
        }
        NSApp.windowsMenu = window
        let help = main.addSubmenu("Help") {
            // Saves a zip of recent crash reports to Downloads for the person to pass on; nothing is sent.
            $0.item("Save Crash Report", #selector(CrashReports.saveCrashReport(_:))).target = CrashReports.shared
        }
        NSApp.helpMenu = help
        return main
    }
}

/// Decides which key-downs the app takes before the web page sees them.
@MainActor
enum ShortcutRouter {
    /// Page editing shortcuts stay with the page; everything else in the menu wins.
    private static let pageKeys: Set<String> = ["c", "v", "x", "a", "z"]

    static func intercept(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command) || flags.contains(.control) else { return false }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags.subtracting([.capsLock, .numericPad, .function]) == .command, pageKeys.contains(key) { return false }
        // The address field's scopes (⌘1–⌘4) win over Select Tab while it has the keyboard.
        if flags.subtracting([.capsLock, .numericPad, .function]) == .command, let digit = Int(key),
           let field = (NSApp.keyWindow?.firstResponder as? NSTextView)?.delegate as? FocusingTextField,
           field.onCommandDigit?(digit) == true { return true }
        return NSApp.mainMenu?.performKeyEquivalent(with: event) ?? false
    }
}

/// Fills Tab ▸ Show Hidden Group with the key window's hidden groups each time it opens.
@MainActor
final class ClosedGroupsMenu: NSObject, NSMenuDelegate {
    static let shared = ClosedGroupsMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let state = (NSApp.keyWindow?.windowController as? BrowserWindowController)?.state
        let folders = state?.closedFolders ?? []
        if folders.isEmpty {
            let empty = NSMenuItem(title: "No Hidden Groups", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for folder in folders {
            let count = state?.tabs(in: folder).count ?? 0
            let item = NSMenuItem(title: "\(folder.name) (\(count) \(count == 1 ? "tab" : "tabs"))",
                                  action: #selector(BrowserWindowController.reopenGroup(_:)), keyEquivalent: "")
            item.representedObject = folder.id
            menu.addItem(item)
        }
    }
}

private extension NSMenu {
    @discardableResult
    func addSubmenu(_ title: String, _ build: (NSMenu) -> Void) -> NSMenu {
        let menu = NSMenu(title: title)
        build(menu)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        addItem(item)
        return menu
    }

    @discardableResult
    func item(_ title: String, _ action: Selector, _ key: String = "",
              _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
        // Marks Ikago's own items: only these can have their shortcuts changed (`KeyBindings`), never the ones macOS adds
        // to the menus (Start Dictation, Emoji & Symbols, AutoFill…), whose keys use fn.
        item.identifier = NSUserInterfaceItemIdentifier(KeyBindings.ownPrefix + NSStringFromSelector(action))
        addItem(item)
        return item
    }

    func separator() { addItem(.separator()) }
}
