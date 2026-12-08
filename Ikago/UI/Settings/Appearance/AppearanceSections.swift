import SwiftUI

/// Settings ▸ Appearance: mode, colors and Liquid Glass.
struct AppearanceSection: View {
    let state: BrowserState

    var body: some View {
        PageSection(title: "Color & Theme") {
            PageRow(title: "Appearance") {
                AppearanceModePicker(state: state).padding(.vertical, 5)
            }
            PageDivider()
            SpaceThemePicker(state: state)
        }
        PageSection(title: "Materials") {
            PageRow(title: "Liquid Glass", subtitle: state.glassLevel.summary,
                    figure: AnyView(GlassLevelFigure(level: state.glassLevel, colors: state.palette))) {
                GlassLevelSlider(level: Binding(get: { state.glassLevel }, set: { state.glassLevel = $0 }))
            }
            PageDivider()
            PageRow(title: "Translucent sidebar", subtitle: "Frosted material tinted with your Space color") {
                Toggle("Translucent sidebar", isOn: Binding(
                    get: { state.browserPreferences.translucentSidebar ?? false },
                    set: { state.browserPreferences.translucentSidebar = $0 }))
                    .labelsHidden().toggleStyle(.switch)
            }
        }
    }
}

/// Settings ▸ Layout ▸ Window: where the address bar sits (the Sidebar layout: in the sidebar or above the page) and how
/// it shows the page in the bar (Top Tabs, and above the page). The one place for the address bar's look.
struct AddressBarSection: View {
    let state: BrowserState

    var body: some View {
        let tabs = state.usesTabsLayout
        let above = state.browserPreferences.addressAbovePage == true
        PageSection(title: "Address Bar") {
            if !tabs {
                PageRow(title: "Position", subtitle: "You can also drag it in Layout ▸ Buttons") {
                    SettingsSegmented(selection: Binding(
                        get: { above },
                        set: { on in withAnimation(.ikago) {
                            state.browserPreferences.addressAbovePage = on ? true : nil
                            if !on { state.chromeLayout.sidebarShowsAddress = true }
                        } }),
                        options: [(false, "In the Sidebar"), (true, "Above the Page")])
                }
            }
            if tabs || above {
                if !tabs { PageDivider() }
                let current = state.tabsAddressStyle
                VStack(alignment: .leading, spacing: 10) {
                    Text("Style").font(.system(size: 13, weight: .medium))
                    HStack(spacing: 14) {
                        ForEach(TabsAddressStyle.allCases) { style in
                            TabsAddressCard(style: style, tabs: tabs, selected: current == style, colors: state.palette) {
                                withAnimation(.ikago) {
                                    let saved: TabsAddressStyle? = style == .wide ? nil : style
                                    if tabs {
                                        state.browserPreferences.tabsAddressStyle = saved
                                    } else {
                                        state.browserPreferences.pageBarStyle = saved
                                    }
                                }
                            }
                        }
                    }
                    Text(current.summary).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .padding(.vertical, 14)
            }
            if !tabs && above {
                PageDivider()
                PageRow(title: "Match the page's color", subtitle: "The bar takes the color the page asks for, so it reads as the page's top") {
                    Toggle("Match the page's color", isOn: Binding(get: { state.browserPreferences.pageColoredBar != false },
                        set: { on in withAnimation(.ikago) { state.browserPreferences.pageColoredBar = on ? nil : false } }))
                        .labelsHidden().toggleStyle(.switch)
                }
            }
        }
    }
}

/// Settings ▸ Layout ▸ Sidebar: how the sidebar shows, and the icon sidebar's hover effect.
struct SidebarSettingsSection: View {
    @Bindable var state: BrowserState

    var body: some View {
        PageSection(title: "Sidebar") {
            Group {
                PageRow(title: "Style", subtitle: "Hidden slides in at the window's edge · ⌃⌘S switches, ⇧⌘S hides",
                        figure: AnyView(SidebarModeFigure(mode: state.sidebarMode, rail: state.usesTabsLayout, colors: state.palette))) {
                    SettingsSegmented(selection: Binding(
                        get: { state.sidebarMode },
                        set: { mode in withAnimation(.ikago) { state.sidebarMode = mode } }),
                        // Top Tabs has no full sidebar. The Sidebar layout has no Off: its tabs are only in the sidebar.
                        options: state.usesTabsLayout ? [(SidebarMode.icons, "Icons"), (.hidden, "Hidden"), (.off, "Off")]
                            : [(.full, "Full"), (.icons, "Icons"), (.hidden, "Hidden")])
                }
                // Only with an icon sidebar: on screen, or hidden and sliding in from the window's edge.
                if state.sidebarMode == .icons || (state.sidebarMode == .hidden && (state.usesTabsLayout || state.browserPreferences.sidebarCompact == true)) {
                    PageDivider()
                    PageRow(title: "Icon sidebar on hover", subtitle: "Grow the icons near the pointer, show their names beside them, or open the full sidebar over the page",
                            figure: AnyView(RailHoverFigure(effect: state.browserPreferences.railHoverEffect, colors: state.palette))) {
                        SettingsMenu(selection: Binding(
                            get: { state.browserPreferences.railHoverEffect },
                            set: { state.browserPreferences.railHoverEffect = $0 }
                        ), options: [(nil, "Off")] + RailHoverEffect.allCases.map { (Optional($0), $0.name) })
                    }
                }
            }
        }
    }
}
