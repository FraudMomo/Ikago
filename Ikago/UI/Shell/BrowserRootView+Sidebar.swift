import SwiftUI

extension BrowserRootView {
    var sidebarLayout: some View {
        HStack(spacing: 0) {
            if docksSidebar {
                sidebarDock
                sidebarResize
            }
            pageColumn.padding(.leading, docksSidebar ? 0 : inset)
                // Reduce Motion: the sidebar cross-fades, and the page takes its place at once instead of sliding with it.
                .transaction(value: docksSidebar) { if reduceMotion { $0.animation = nil } }
        }
        // Every margin of the window moves it, the side ones too when the sidebar is hidden (bars and the page are on top).
        .background(WindowDragArea())
    }

    /// The page. In Top Tabs the tab row (`SidebarTopTabs`) and the address bar (`TabsToolbar`) sit above it, each
    /// in its own host like the sidebar; the address bar is the top of the page's card, and the active tab arches into
    /// it, so tab, address and page read as one sheet. One content card either way, so switching never moves the page
    /// between hosts.
    private var pageColumn: some View {
        let trailing = inset + (chrome.showPageAssistant && state.browserPreferences.pageIntelligence == true ? PageAssistantView.width : 0)
        return VStack(spacing: 0) {
            if state.showsSidebarTopTabs {
                IsolatedHost(chrome: chrome) {
                    SidebarTopTabs(state: state, chrome: chrome, commands: commands, leadingReserve: tabRowLeadingReserve)
                }
                .frame(height: SidebarTopTabs.height(state))
                .padding(.trailing, trailing)
                .transition(.opacity.combined(with: .offset(y: -8)))
                // In split view each pane has its own bar (`PaneBar`); this one gives way to them.
                if !state.showsPaneBars {
                IsolatedHost(chrome: chrome) {
                    TabsToolbar(state: state, chrome: chrome, palette: palette, commands: commands)
                }
                .frame(height: state.tabsToolbarHeight)
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: state.pageCornerRadius, topTrailingRadius: state.pageCornerRadius,
                                           style: .continuous)
                        .fill(state.tabSheetColor)
                }
                // No rule under it: tab, address and page are one sheet in one color, so the active tab's arch runs
                // straight down into the page.
                .padding(.trailing, trailing)
                .transition(.opacity)
                }
                if state.showsBookmarksBar {
                    IsolatedHost(chrome: chrome) { TopBookmarksBar(state: state, commands: commands) }
                        .frame(height: TopBookmarksBar.height)
                        .background(Rectangle().fill(state.tabSheetColor))
                        .padding(.trailing, trailing)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            // The Sidebar layout's address bar above the page (Dia's place for it): the top of the page's card, the
            // address only, since the sidebar keeps the controls.
            if state.showsPageAddressBar {
                IsolatedHost(chrome: chrome) {
                    TabsToolbar(state: state, chrome: chrome, palette: palette, commands: commands, addressOnly: true)
                }
                .frame(height: state.tabsToolbarHeight)
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: state.pageCornerRadius, topTrailingRadius: state.pageCornerRadius,
                                           style: .continuous)
                        .fill(state.tabSheetColor)
                }
                .padding(.top, inset > 1 ? 0 : inset)
                .padding(.trailing, trailing)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -8)))
            }
            contentCard
        }
    }

    /// Room at the tab row's start for the traffic lights, which end 79 pt into the window. The same tabs position
    /// with the rail shown or hidden, so the row doesn't shift when the rail comes and goes.
    private var tabRowLeadingReserve: CGFloat {
        guard !state.isFullScreen else { return 0 }  // the lights are in macOS's titlebar then
        let column = docksSidebar ? inset + BrowserState.sidebarRailWidth + CGFloat(state.sidebarGap) : inset
        return max(0, 87 - column)
    }

    @ViewBuilder private var sidebarResize: some View {
        if state.sidebarIsRail { Color.clear.frame(width: state.sidebarGap) }
        else { SidebarResizeHandle(state: state, width: state.sidebarGap) }
    }

    /// The docked sidebar is one panel that slides in from the window's leading edge and out the same way, with the page
    /// moving along its edge. Its contents never resize with it: the panel keeps its width and travels. The traffic lights in
    /// its top row travel with it (`TrafficLightsMotion`, on the same spring). With Reduce Motion it cross-fades.
    private var sidebarDock: some View {
        Group {
            // Changing form, the leaving contents ease out toward the window's edge and the new ones come in from it, while
            // the panel's width follows.
            if state.sidebarIsRail { SidebarRail(state: state, chrome: chrome, commands: commands).transition(formTransition(10)) }
            else {
                IsolatedHost(chrome: chrome) { SidebarView(state: state, chrome: chrome, palette: palette, commands: commands) }
                    .frame(width: state.sidebarWidth).transition(formTransition(28))
            }
        }
        .frame(width: sidebarShownWidth, alignment: .leading)
        // Top Tabs: the rail starts under the tab row, level with the address bar.
        .padding(.top, state.showsSidebarTopTabs ? SidebarTopTabs.height(state) - inset : 0)
        .clipped()
        // Joined to the window (glass off), the sidebar draws nothing of its own: it and the tab row above the page are
        // one surface, the window's, and only the page is a card. With glass on it keeps its glass panel.
        .modifier(SidebarDockSurface(state: state, radius: radius))
        .padding([.leading, .top, .bottom], inset)
        .frame(width: sidebarShownWidth + inset)
        .transition(reduceMotion ? .opacity : .move(edge: .leading))
    }
}

extension BrowserRootView {
    /// The sidebar's contents as it changes form: a fade with a short travel toward the window's leading edge.
    func formTransition(_ travel: CGFloat) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(x: -travel))
    }
}

private struct SidebarDockSurface: ViewModifier {
    let state: BrowserState
    let radius: CGFloat
    func body(content: Content) -> some View {
        if state.sidebarJoinsWindow { content }
        else { content.sidebarPanel(state.palette, radius: radius, translucent: state.browserPreferences.translucentSidebar == true) }
    }
}

