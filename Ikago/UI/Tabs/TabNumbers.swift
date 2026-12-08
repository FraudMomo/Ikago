import AppKit
import SwiftUI

/// While ⌘ alone is held a moment, each tab ⌘1–⌘9 would choose shows its number (`TabNumberBadge`): in the sidebar's
/// rows and Essentials, and in Top Tabs. Only tabs in sight are numbered (`numberedTabs`); ⌘9 is the last of them. Any
/// other key, a click, letting go or leaving Ikago hides them, so a quick shortcut never flashes them.
@MainActor
enum TabNumbers {
    /// How long ⌘ is held before the numbers show.
    private static let delay = Duration.milliseconds(450)
    private static var pending: Task<Void, Never>?
    private static weak var shown: ChromeModel?
    private static var monitor: Any?
    private static var resign: NSObjectProtocol?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { event in
            handle(event)
            return event
        }
        resign = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { hide() }
        }
    }

    private static func commandAlone(_ flags: NSEvent.ModifierFlags) -> Bool {
        flags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]) == .command
    }

    private static func handle(_ event: NSEvent) {
        guard event.type == .flagsChanged, commandAlone(event.modifierFlags),
              let controller = event.window?.windowController as? BrowserWindowController else {
            hide()
            return
        }
        hide()
        let chrome = controller.chrome
        pending = Task { @MainActor [weak chrome] in
            guard (try? await Task.sleep(for: delay)) != nil, let chrome, NSApp.isActive,
                  commandAlone(NSEvent.modifierFlags) else { return }
            withAnimation(.ikagoQuick) { chrome.showsTabNumbers = true }
            shown = chrome
        }
    }

    private static func hide() {
        pending?.cancel()
        pending = nil
        guard let chrome = shown else { return }
        shown = nil
        withAnimation(.ikagoQuick) { chrome.showsTabNumbers = false }
    }
}

extension BrowserState {
    /// The tabs ⌘1–⌘9 choose, as they are on screen: Essentials, then the list's rows top to bottom. A folded group's
    /// tabs are out of sight, so they take no number; a split view is one row, so one number (its first tab).
    var numberedTabs: [TabItem] {
        func shown(_ rows: [SidebarOutline.Row]) -> [String] {
            rows.flatMap { row -> [String] in
                switch row.kind {
                case .tabs(let ids): Array(ids.prefix(1))
                case .group: row.isOpen ? shown(row.children) : []
                case .chats(let ids): row.isOpen ? ids : []
                case .divider, .essentials: []
                }
            }
        }
        let grid = presentsSidebarPinGrid ? sidebarGridPinnedTabs : []
        return grid + shown(sidebarOutline.rows).compactMap { tab($0) }
    }

    /// The number ⌘1–⌘9 chooses this tab by: the first eight tabs on screen, and the last one by ⌘9.
    func tabNumber(of id: String) -> Int? {
        let order = numberedTabs
        if let index = order.prefix(8).firstIndex(where: { $0.id == id }) { return index + 1 }
        return order.last?.id == id ? 9 : nil
    }

    /// ⌘1–⌘8 choose that tab on screen, ⌘9 the last (`numberedTabs`).
    func selectNumberedTab(_ number: Int) {
        let order = numberedTabs
        guard let tab = number == 9 ? order.last : order.dropFirst(number - 1).first else { return }
        select(tab.id)
    }
}

/// A tab's ⌘ number: a small ink keycap.
struct TabNumberBadge: View {
    let number: Int
    let colors: Palette

    var body: some View {
        Text("\(number)")
            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
            .foregroundStyle(colors.inkInverse)
            .frame(minWidth: 17, minHeight: 17)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(colors.ink.opacity(0.88)))
            .accessibilityLabel("Command \(number)")
    }
}

extension View {
    /// The tab's ⌘ number at `alignment` while ⌘ is held.
    func tabNumber(_ id: String, state: BrowserState, chrome: ChromeModel, colors: Palette,
                   alignment: Alignment = .trailing, padding: EdgeInsets = EdgeInsets()) -> some View {
        overlay(alignment: alignment) {
            if chrome.showsTabNumbers, let number = state.tabNumber(of: id) {
                TabNumberBadge(number: number, colors: colors)
                    .padding(padding)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    .allowsHitTesting(false)
            }
        }
    }
}
