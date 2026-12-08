import SwiftUI

// MARK: - Pinned tabs grid
/// Pinned tabs as tiles at the top of the sidebar.
struct PinnedTabsGrid: View {
    let state: BrowserState
    let chrome: ChromeModel
    weak var commands: BrowserCommands?
    var onSelection: (() -> Void)? = nil
    var columnCount = 3

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredID: String?
    @Environment(\.sidebarScrolling) private var scrolling
    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 8), count: columnCount) }

    var body: some View {
        let colors = state.palette
        LazyVGrid(columns: columns, spacing: 8) {
                ForEach(state.sidebarGridPinnedTabs) { tab in
                    let active = tab.id == state.activeTabID
                    Button { TabClick.handle(tab, state: state, chrome: chrome, commands: commands) { withAnimation(.ikago) { state.select(tab.id) }; onSelection?() } } label: {
                        FaviconView(tab: tab, size: 18)
                            .attentionCorner(tab, active: active, surface: "grid")
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.spokenTitle)
                    .recordLayout("grid-tab-\(tab.id)")
                    .overlay(alignment: .bottomTrailing) {
                        TabAudioButton(tab: tab, colors: colors, commands: commands)
                            .background { if tab.isMuted || tab.isPlayingAudio { Circle().fill(colors.panel) } }
                            .padding(2)
                    }
                    .background {
                        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                            .fill(hoveredID == tab.id ? colors.hover.opacity(2) : colors.glass ? .clear : colors.hover)
                            .animation(reduceMotion ? nil : .easeOut(duration: hoveredID == tab.id ? 0.1 : 0.2), value: hoveredID == tab.id)
                        TabSelectionHighlight(shape: RoundedRectangle(cornerRadius: Radius.card, style: .continuous), active: active,
                                              colors: colors)
                    }
                    // Glass tiles with Liquid Glass on, like every other control in the sidebar.
                    .glassControl(RoundedRectangle(cornerRadius: Radius.card, style: .continuous), colors, reacts: false)
                    .tabNumber(tab.id, state: state, chrome: chrome, colors: colors, alignment: .topTrailing,
                               padding: EdgeInsets(top: 3, leading: 0, bottom: 0, trailing: 3))
                    .onHover { inside in
                        guard !scrolling, chrome.coversTabs == false || !inside else { return }
                        if inside { hoveredID = tab.id }
                        else if hoveredID == tab.id { hoveredID = nil }
                    }
                    .onChange(of: scrolling) { _, now in if now, hoveredID == tab.id { hoveredID = nil } }
                    .onChange(of: chrome.coversTabs) { _, now in if now, hoveredID == tab.id { hoveredID = nil } }
                    .opacity(tab.isUnloaded ? 0.48 : 1)
                    .tabPeek(tab, commands: commands)
                    .contextMenu { TabContextMenu(tab: tab, state: state, commands: commands) }
                    .onMiddleClick { withAnimation(.ikago) { commands?.closeTab(tab.id) } }
                    .onDrag {
                        chrome.beginTabDrag(tab.id)
                        return TabDrag.provider(tab.id)
                    }
                }
            }
        .animation(reduceMotion ? nil : .ikagoQuick, value: state.sidebarGridPinnedTabs.map(\.id))
        .onDisappear { hoveredID = nil }
    }
}
