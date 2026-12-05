import AppKit
import SwiftUI

/// The Menu control (Customize): the browser's everyday commands in one menu, wherever the person places it. A real
/// macOS menu, so it opens at once and reads like the menu bar's: new tabs and windows, the places Ikago keeps, the page
/// in front with a zoom row of its own, then Settings. Each item runs the main menu's command, with its shortcut.
struct BrowserMenuButton: View {
    let state: BrowserState
    let colors: Palette
    var size: CGFloat = 28
    weak var commands: BrowserCommands?
    @State private var anchor = MenuAnchorBox()

    var body: some View {
        ChromeButton(symbol: ChromeItem.menu.symbol, help: "Menu", colors: colors, size: size) {
            guard let view = anchor.view, let controller = commands as? BrowserWindowController else { return }
            BrowserMenu.popUp(below: view, controller: controller, state: state)
        }
        .background(MenuAnchorView(box: anchor))
        .accessibilityLabel("Menu")
    }
}

@MainActor
enum BrowserMenu {
    static func popUp(below view: NSView, controller: BrowserWindowController, state: BrowserState) {
        let menu = NSMenu()
        let wc = BrowserWindowController.self
        func add(_ title: String, _ symbol: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = controller
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            // The shortcut the main menu has for it, which the person may have changed (`KeyBindings`).
            if let main = mainMenuItem(action) {
                item.keyEquivalent = main.keyEquivalent
                item.keyEquivalentModifierMask = main.keyEquivalentModifierMask
            }
            menu.addItem(item)
        }
        func settings(_ title: String, _ symbol: String, _ category: SettingsCategory) {
            let item = ActionMenuItem(title: title) {
                state.settingsCategory = category
                controller.openPage(.settings)
            }
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }

        add("New Tab", "plus", #selector(wc.newTab(_:)))
        add("New Window", "macwindow", #selector(wc.newWindow(_:)))
        add("New Private Window", MenuSymbol.privateWindow, #selector(wc.newPrivateWindow(_:)))
        menu.addItem(.separator())
        add("History", ChromeItem.history.symbol, #selector(wc.showHistory(_:)))
        add("Downloads", ChromeItem.downloads.symbol, #selector(wc.showDownloads(_:)))
        add("Bookmarks", ChromeItem.bookmarks.symbol, #selector(wc.showBookmarks(_:)))
        settings("Extensions", ChromeItem.siteInfo.symbol, .extensions)
        settings("Passwords", "key", .passwords)
        add("Clear Browsing Data…", "trash", #selector(wc.clearBrowsingHistory(_:)))
        menu.addItem(.separator())
        let zoom = NSMenuItem()
        let row = NSHostingView(rootView: ZoomRow(controller: controller, menu: menu))
        row.frame = NSRect(x: 0, y: 0, width: 260, height: 30)
        row.autoresizingMask = [.width]
        zoom.view = row
        menu.addItem(zoom)
        add("Find…", "text.magnifyingglass", #selector(wc.findInPage(_:)))
        add("Translate Page", "translate", #selector(wc.translatePage(_:)))
        add("Save Page…", "square.and.arrow.down", #selector(wc.savePageAs(_:)))
        add("Print…", "printer", #selector(wc.printCurrentPage(_:)))
        menu.addItem(.separator())
        add("Settings", ChromeItem.settings.symbol, #selector(wc.showIkagoSettings(_:)))

        // macOS 27 hides menu items' images unless an item asks for them.
        if #available(macOS 27, *) { for item in menu.items where item.image != nil { item.preferredImageVisibility = .visible } }
        let below = view.isFlipped ? view.bounds.height + 4 : -4
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: below), in: view)
    }

    private static func mainMenuItem(_ action: Selector, in menu: NSMenu? = NSApp.mainMenu) -> NSMenuItem? {
        for item in menu?.items ?? [] {
            if item.action == action { return item }
            if let found = mainMenuItem(action, in: item.submenu) { return found }
        }
        return nil
    }
}

/// The menu's zoom row: the page's zoom with − and +, the percent to go back to actual size, and full screen. The menu
/// stays open while zooming, so the page can be watched as it changes.
private struct ZoomRow: View {
    let controller: BrowserWindowController
    weak var menu: NSMenu?
    @State private var percent: Int?

    init(controller: BrowserWindowController, menu: NSMenu) {
        self.controller = controller
        self.menu = menu
        _percent = State(initialValue: controller.activeController?.page?.zoomPercent)
    }

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "magnifyingglass").frame(width: 16).padding(.trailing, 8)
            Text("Zoom")
            Spacer(minLength: 12)
            ZoomRowButton(help: "Zoom Out") { zoom(controller.zoomOutPage) } label: { Image(systemName: "minus") }
            ZoomRowButton(help: "Actual Size") { zoom(controller.resetPageZoom) } label: {
                Text(percent.map { "\($0)%" } ?? "–").monospacedDigit().frame(minWidth: 40)
            }
            ZoomRowButton(help: "Zoom In") { zoom(controller.zoomInPage) } label: { Image(systemName: "plus") }
            Divider().frame(height: 14).padding(.horizontal, 4)
            ZoomRowButton(help: "Full Screen") {
                menu?.cancelTracking()
                controller.window?.toggleFullScreen(nil)
            } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
        }
        .font(.system(size: 13))
        .disabled(percent == nil)
        // As the items: icon centred 24 pt in, title at 42.
        .padding(.leading, 16).padding(.trailing, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func zoom(_ action: (Any?) -> Void) {
        action(nil)
        read()
    }

    private func read() { percent = controller.activeController?.page?.zoomPercent }
}

/// A small button in the zoom row, with the hover fill a menu item has.
private struct ZoomRowButton<Label: View>: View {
    let help: String
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label.frame(minWidth: 26, minHeight: 22)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.primary.opacity(hovering ? 0.1 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
