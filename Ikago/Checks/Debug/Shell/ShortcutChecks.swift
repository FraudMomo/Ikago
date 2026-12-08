#if DEBUG
import AppKit

/// Changeable shortcuts: the command bar's default, a change reaching the menu, refusing one in use, and resets.
@MainActor
enum ShortcutChecks {
    static func run(_ browser: BrowserWindowController) {
        let state = browser.state
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST shortcuts \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let saved = state.browserPreferences.keyBindings
        let id = NSStringFromSelector(#selector(BrowserWindowController.openCommandBar(_:)))
        func item() -> NSMenuItem? {
            var found: NSMenuItem?
            func visit(_ menu: NSMenu) { for i in menu.items { if i.action == #selector(BrowserWindowController.openCommandBar(_:)) { found = i }; i.submenu.map(visit) } }
            NSApp.mainMenu.map(visit)
            return found
        }
        state.browserPreferences.keyBindings = nil
        KeyBindings.apply(nil)
        check(item()?.keyEquivalent == "k" && item()?.keyEquivalentModifierMask == [.command, .shift],
              "the command bar is ⇧⌘K by default, not ⌘K")
        let custom = KeyCombo(key: "k", modifiers: NSEvent.ModifierFlags([.command, .option, .control]).rawValue)
        state.browserPreferences.keyBindings = [id: custom]
        KeyBindings.apply(state.browserPreferences.keyBindings)
        check(item()?.keyEquivalent == "k" && item()?.keyEquivalentModifierMask == [.command, .option, .control] && KeyBindings.menuHas(id, custom),
              "a changed shortcut reaches the menu")
        let builtIn = KeyCombo(key: "j", modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)
        KeyBindings.apply([id: builtIn])
        check(!KeyBindings.menuHas(id, builtIn), "a shortcut another menu item has is noticed as not taken")
        let taken = KeyCombo(key: "t", modifiers: NSEvent.ModifierFlags.command.rawValue)
        check(KeyBindings.conflict(for: taken, except: id, bindings: state.browserPreferences.keyBindings)?.title == "New Tab",
              "a shortcut another command uses is found")
        check(!KeyCombo(key: "j", modifiers: NSEvent.ModifierFlags.option.rawValue).isUsable, "a shortcut without ⌘ or ⌃ is refused")
        state.browserPreferences.keyBindings = [id: .none]
        KeyBindings.apply(state.browserPreferences.keyBindings)
        check(item()?.keyEquivalent == "", "a removed shortcut leaves the command without one")
        state.browserPreferences.keyBindings = saved
        KeyBindings.apply(saved)
        check(saved != nil || item()?.keyEquivalent == "k", "reset puts the built-in shortcut back")
        // No menu item, Ikago's or macOS's, may fire on a key alone: a bare letter would run while typing on pages (plain
        // D started dictation and E the emoji picker when built-in items lost their fn).
        var bare: [String] = []
        func visit(_ menu: NSMenu) {
            for item in menu.items {
                if let sub = item.submenu { visit(sub); continue }
                let mask = item.keyEquivalentModifierMask.intersection([.command, .control, .option, .function])
                let special = item.keyEquivalent.unicodeScalars.first.map { $0.value >= 0xF700 || $0.value == 27 } ?? true
                if !item.keyEquivalent.isEmpty, mask.isEmpty, !special { bare.append(item.title) }
            }
        }
        NSApp.mainMenu.map(visit)
        check(bare.isEmpty, "no menu item fires on a key alone (\(bare.joined(separator: ", ")))")

        let folders = state.bookmarkFolders
        let bookmarks = state.bookmarks
        let newTabMode = state.newTabMode
        defer {
            state.bookmarkFolders = folders
            state.bookmarks = bookmarks
            state.newTabMode = newTabMode
            KeyBindings.apply(saved)
        }
        let root = BookmarkFolder(name: "Shortcut Check Folder")
        let nested = BookmarkFolder(name: "Nested Folder", parentID: root.id)
        state.bookmarkFolders.append(contentsOf: [root, nested])
        state.bookmarks.append(Bookmark(url: "https://shortcut-check.example", title: "Nested Bookmark", folderID: nested.id))
        if let menu = NSApp.mainMenu?.items.first(where: { $0.title == "Bookmarks" })?.submenu {
            BookmarksMenu.shared.update(menu, properties: .propertyItemKeyEquivalent)
            check(!menu.items.compactMap(\.submenu).contains { $0.identifier?.rawValue == root.id },
                  "a shortcut-only update leaves bookmark rows unbuilt")
            BookmarksMenu.shared.update(menu)
            let rootMenu = menu.items.compactMap(\.submenu).first { $0.identifier?.rawValue == root.id }
            rootMenu.map { BookmarksMenu.shared.update($0) }
            let nestedMenu = rootMenu?.items.first?.submenu
            nestedMenu.map { BookmarksMenu.shared.update($0) }
            check(rootMenu?.items.map(\.title) == [nested.name] && nestedMenu?.items.map(\.title) == ["Nested Bookmark"],
                  "bookmark submenu updates stay within their folders")
            check(nestedMenu?.items.first?.image != nil, "bookmark icons are available for display")
            func keyDown(_ key: String, code: UInt16, modifiers: NSEvent.ModifierFlags) -> NSEvent? {
                NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: browser.window?.windowNumber ?? 0, context: nil,
                                 characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)
            }
            let unmatched = keyDown("9", code: 25, modifiers: [.command, .control, .option, .shift])
            check(unmatched.map(ShortcutRouter.intercept) == false, "shortcut lookup finishes when nested bookmarks contain no match")
            state.newTabMode = .home
            KeyBindings.apply(nil)
            // The test launches in the background, where AppKit may have no key window for target resolution.
            let newTabItem = NSApp.mainMenu?.item(withTitle: "File")?.submenu?.item(withTitle: "New Tab")
            let previousTarget = newTabItem?.target
            newTabItem?.target = browser
            defer { newTabItem?.target = previousTarget }
            let before = state.tabs.count
            let newTab = keyDown("t", code: 17, modifiers: .command)
            let handled = newTab.map(ShortcutRouter.intercept) == true
            check(handled && state.tabs.count == before + 1, "⌘T opens a tab with nested bookmarks present")
            if state.tabs.count == before + 1 { browser.closeCurrentTab(nil) }
        } else {
            check(false, "Bookmarks menu is available")
        }
        print("IKTEST shortcutchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
