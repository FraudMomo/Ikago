import SwiftUI

/// A tab, or a split group shown as one item, in sidebar order.
enum TabListItem: Identifiable {
    case tab(TabItem)
    case group([TabItem])

    var id: String {
        switch self {
        case .tab(let tab): tab.id
        case .group(let tabs): "split:" + tabs.map(\.id).joined(separator: ",")
        }
    }

    func containsTab(_ id: String?) -> Bool {
        switch self {
        case .tab(let tab): tab.id == id
        case .group(let tabs): tabs.contains { $0.id == id }
        }
    }
}

extension BrowserState {
    /// Groups split tabs into one item, placed where the group's first listed tab is.
    /// `seen` is shared across lists so a group appears once.
    func listItems(_ list: [TabItem], seen: inout Set<String>) -> [TabListItem] {
        var items: [TabListItem] = []
        for tab in list where !seen.contains(tab.id) {
            if let group = splitGroup(of: tab.id) {
                let members = group.compactMap { self.tab($0) }
                members.forEach { seen.insert($0.id) }
                items.append(.group(members))
            } else {
                seen.insert(tab.id)
                items.append(.tab(tab))
            }
        }
        return items
    }
}

/// A split group in the sidebar: one rounded row holding a chip per tab. Click a chip to
/// focus it; hover for "Separate"; right-click for more.
struct SplitGroupRow: View {
    let tabs: [TabItem]
    let state: BrowserState
    let chrome: ChromeModel
    let colors: Palette
    weak var commands: BrowserCommands?
    /// Off in the native list (`SidebarOutlineList`), which takes the drops itself.
    var dropsHere = true
    @State private var hovering = false

    var body: some View {
        let shown = tabs.contains { $0.id == state.activeTabID }
        HStack(spacing: 2) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                if index > 0 { Rectangle().fill(colors.separator).frame(width: 1, height: 16) }
                SplitChip(tab: tab, focused: tab.id == state.activeTabID && tabs.count > 1, colors: colors, compact: tabs.count > 2, commands: commands)
                    .onTapGesture { withAnimation(.ikago) { state.select(tab.id) } }
                    .contextMenu { TabContextMenu(tab: tab, state: state, commands: commands) }
                    .onMiddleClick { withAnimation(.ikago) { commands?.closeTab(tab.id) } }
                    .onDrag {
                        chrome.beginTabDrag(tab.id)
                        return TabDrag.provider(tab.id)
                    }
            }
            if hovering {
                Button { withAnimation(.ikago) { state.unsplitGroup(containing: tabs[0].id) } } label: {
                    Image(systemName: "rectangle.split.2x1").font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(colors.hover.opacity(1.5)))
                }
                .buttonStyle(.plain)
                .foregroundStyle(colors.secondary)
                .help("Separate Tabs")
                .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 34)
        .background {
            TabSelectionHighlight(shape: RoundedRectangle(cornerRadius: Radius.row, style: .continuous), active: shown,
                                  colors: colors)
            if !shown {
                RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(hovering ? colors.hover.opacity(1.6) : colors.hover)
            }
        }
        .contentShape(Rectangle())
        .modifier(SplitRowDrops(tab: tabs[0], state: state, chrome: chrome, on: dropsHere))
        .sidebarHover($hovering)
        .animation(.ikagoQuick, value: hovering)
        .contextMenu {
            MenuButton("Rotate Split", MenuSymbol.rotateSplit) { withAnimation(.ikago) { state.toggleSplitOrientation() } }
            Divider()
            MenuButton("Separate Tabs", MenuSymbol.closeSplit) { withAnimation(.ikago) { state.unsplitGroup(containing: tabs[0].id) } }
        }
    }
}

/// One tab inside a split group (sidebar row or top-row tab).
struct SplitChip: View {
    let tab: TabItem
    let focused: Bool
    let colors: Palette
    var compact = false
    weak var commands: BrowserCommands?
    var onClose: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 5) {
            FaviconView(tab: tab, size: 14)
            if !compact || focused {
                Text(tab.displayTitle).font(.system(size: 12, weight: focused ? .semibold : .regular))
                    .foregroundStyle(focused ? colors.text : colors.secondary)
                    .fadeTruncated(fade: 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if focused && tab.isLoading { PageLoadButton(tab: tab, colors: colors, commands: commands) }
            if let onClose {
                SplitTabButton(symbol: "xmark", label: "Close Tab", colors: colors, action: onClose)
                    .transition(.opacity)
            }
        }
        .padding(.leading, 7)
        .padding(.trailing, onClose == nil ? 7 : 4)
        .frame(maxWidth: compact && !focused ? 30 : .infinity, minHeight: 26)
        .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(focused ? colors.hover.opacity(1.6) : .clear))
        .overlay(alignment: .bottom) { PageLoadProgress(tab: tab, colors: colors).padding(.horizontal, 7) }
        .contentShape(Rectangle())
        .help(tab.displayTitle)
    }
}

private struct SplitRowDrops: ViewModifier {
    let tab: TabItem
    let state: BrowserState
    let chrome: ChromeModel
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.tabDropTarget(tab, axis: .vertical, state: state, chrome: chrome) } else { content }
    }
}
