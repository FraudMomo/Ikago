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
        // The window's surface: with Liquid Glass, glass over the window's color, running past the window's edges so its own
        // rim is never seen. Every margin of the window moves it, the side ones too when the sidebar is hidden (bars and
        // the page are on top).
        .background {
            if state.windowIsGlass {
                // Light or dark glass by the Space's color, not the mode, as the ink on it is.
                Color.clear.surface(Rectangle(), state.palette).padding(-Radius.window).allowsHitTesting(false)
                    .environment(\.colorScheme, state.palette.surfaceIsDark ? .dark : .light)
            }
            WindowDragArea()
        }
    }

    /// The page. In Top Tabs the tab row (`SidebarTopTabs`) sits on the window's surface above the page's card, in its own
    /// host like the sidebar, and the card holds the address bar (`TabsToolbar`, in its own host too), the bookmarks bar and
    /// the page (`topTabsCard`). One content card either way, so switching never moves the page between hosts.
    private var pageColumn: some View {
        let trailing = inset + pageAssistantWidth
        return VStack(spacing: 0) {
            if state.showsSidebarTopTabs {
                IsolatedHost(chrome: chrome) {
                    SidebarTopTabs(state: state, chrome: chrome, commands: commands, leadingReserve: tabRowLeadingReserve)
                }
                .frame(height: SidebarTopTabs.height(state))
                .padding(.trailing, trailing)
                .transition(.opacity.combined(with: .offset(y: -8)))
                topTabsCard
                    .padding(.trailing, trailing)
                    .padding(.bottom, inset)
            }
            // The Sidebar layout's address bar above the page: the top of the page's card, the
            // address only, since the sidebar keeps the controls.
            if state.showsPageBarAbove {
                IsolatedHost(chrome: chrome) {
                    TabsToolbar(state: state, chrome: chrome, palette: palette, commands: commands, addressOnly: true)
                }
                .frame(height: state.tabsToolbarHeight)
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: state.pageCornerRadius, topTrailingRadius: state.pageCornerRadius,
                                           style: .continuous)
                        .fill(state.pageBarColor)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: state.pageThemeColor)
                }
                .overlay(alignment: .bottom) { PageBarEdge(colors: state.palette) }
                .padding(.top, inset)
                .padding(.trailing, trailing)
                .transition(reduceMotion || state.showsPaneBars ? .identity : .opacity.combined(with: .offset(y: -8)))
            }
            if !state.showsSidebarTopTabs {
                contentCard
                    .transaction(value: state.showsPaneBars) {
                        $0.animation = nil
                        $0.disablesAnimations = true
                    }
            }
        }
        // Entering or leaving split view swaps the single address bar for each pane's own 34 pt bar in place:
        // animating that swap would slide the page up from the bottom while both bars coexist.
        .transaction(value: state.showsPaneBars) {
            $0.animation = nil
            $0.disablesAnimations = true
        }
    }

    /// Top Tabs' page card: the address bar and the bookmarks bar (the active page's color when it has one, else the
    /// card's own color, so the active tab grows out of it), and the page. It runs to the window's right, bottom and (with
    /// the rail hidden) left edges with no margin: the window's own bottom corners round it, while its top corners round
    /// under the tab row (`topTabsCardCorner`, both leading and trailing) whenever not in full screen. Only its top edge
    /// has a hairline, which the tab row draws (`PageCardTopEdge`) so the active tab can open it.
    private var topTabsCard: some View {
        let corner = state.topTabsCardCorner
        let hasSharedBar = !state.showsPaneBars || state.showsBookmarksBar
        let barPalette = state.topTabsBarPalette
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                // In split view each pane has its own bar (`PaneBar`); this one gives way to them.
                if !state.showsPaneBars {
                    IsolatedHost(chrome: chrome) {
                        TabsToolbar(state: state, chrome: chrome, palette: palette, commands: commands)
                    }
                    .frame(height: state.tabsToolbarHeight)
                    .transition(.opacity)
                }
                if state.showsBookmarksBar {
                    IsolatedHost(chrome: chrome) { TopBookmarksBar(state: state, commands: commands) }
                        .frame(height: TopBookmarksBar.height)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            // In split view only the shared top bars take the sheet fill, leaving split gaps on the window's surface.
            .background {
                if state.showsPaneBars && state.showsBookmarksBar {
                    UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous)
                        .fill(state.topTabsSheetColor)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: state.pageThemeColor)
                }
            }
            // The bars end in a hairline, so a white page under a white sheet still reads as the page.
            .overlay(alignment: .bottom) {
                if hasSharedBar { PageBarEdge(colors: barPalette) }
            }
            pageView
        }
        .background {
            if !state.showsPaneBars {
                UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous)
                    .fill(state.topTabsSheetColor)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: state.pageThemeColor)
            }
        }
        // The top edge's hairline turns down both rounded top corners (the tab row draws the span between them).
        .overlay(alignment: .topLeading) {
            if corner > 0 && hasSharedBar {
                PageCardCornerEdge(radius: corner, color: state.palette.ring)
            }
        }
        .overlay(alignment: .topTrailing) {
            if corner > 0 && hasSharedBar {
                PageCardCornerEdge(radius: corner, color: state.palette.ring, trailing: true)
            }
        }
    }

    /// Room at the tab row's start for the traffic lights, which end 79 pt into the window. The same tabs position
    /// with the rail shown or hidden, so the row doesn't shift when the rail comes and goes.
    private var tabRowLeadingReserve: CGFloat {
        guard !state.isFullScreen else { return 0 }  // the lights are in macOS's titlebar then
        let column = docksSidebar ? BrowserState.sidebarRailWidth + CGFloat(state.sidebarGap) : inset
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
        .padding(.top, state.showsSidebarTopTabs ? SidebarTopTabs.height(state) : 0)
        .clipped()
        // The sidebar draws nothing of its own: it, the tab row above the page and the margins around the page are one
        // surface, the window's, and only the page is a card.
        .transition(reduceMotion ? .opacity : .move(edge: .leading))
    }
}

extension BrowserRootView {
    /// The sidebar's contents as it changes form: a fade with a short travel toward the window's leading edge.
    func formTransition(_ travel: CGFloat) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(x: -travel))
    }
}


/// The thin line between an address bar above the page and the page itself: quiet, a hair (one device pixel), just
/// enough that a page the bar's own color doesn't run into it.
struct PageBarEdge: View {
    let colors: Palette
    @Environment(\.displayScale) private var scale

    var body: some View {
        Rectangle().fill(colors.separator).frame(height: 1 / max(1, scale))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
