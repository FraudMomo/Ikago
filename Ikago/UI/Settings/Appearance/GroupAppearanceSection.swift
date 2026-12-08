import SwiftUI

/// Tab groups: one switch for their look (the Sidebar layout), and where they show and sit in the tab row (Top Tabs).
struct GroupAppearanceSection: View {
    let state: BrowserState

    var body: some View {
        PageSection(title: "Tab Groups", footer: state.usesTabsLayout
                    ? "Right-click a group to change its color or hide it. Drag a group's chip between tabs to move it with its tabs."
                    : "Right-click a group to change its color or hide it.") {
            if state.usesTabsLayout {
                PageRow(title: "Where groups show", subtitle: "Chips in the tab row, or tiles in the icon sidebar",
                        figure: AnyView(GroupPlacementFigure(placement: state.groupPlacement, style: state.topTabsStyle, colors: state.palette))) {
                    SettingsSegmented(selection: Binding(
                        get: { state.groupPlacement },
                        set: { placement in withAnimation(.ikago) { state.browserPreferences.groupPlacement = placement == .topBar ? nil : placement } }),
                        options: GroupPlacement.allCases.map { ($0, $0.name) })
                }
                if state.groupPlacement == .topBar {
                    PageDivider()
                    PageRow(title: "Groups in the tab row", subtitle: "Among the tabs wherever you drag them, or all at the start or the end of the row",
                            figure: AnyView(GroupOrderFigure(order: state.tabRowGroupOrder, colors: state.palette))) {
                        SettingsSegmented(selection: Binding(
                            get: { state.tabRowGroupOrder },
                            set: { order in withAnimation(.ikago) { state.browserPreferences.tabRowGroups = order == .anywhere ? nil : order } }),
                            options: TabRowGroupOrder.allCases.map { ($0, $0.name) })
                    }
                }
            } else {
                PageRow(title: "Style", subtitle: "An indented folder list, each group on a soft card of its color, or a color pill heading its card",
                        figure: AnyView(GroupStyleFigure(style: state.groupLabelStyle, edge: state.groupsShowColorEdge, colors: state.palette))) {
                    SettingsSegmented(selection: Binding(
                        get: { state.groupLabelStyle },
                        set: { style in withAnimation(.ikago) { state.groupLabelStyle = style } }),
                        options: GroupLabelStyle.allCases.map { ($0, $0.name) })
                }
                if state.groupsAsPills {
                    PageDivider()
                    PageRow(title: "Color edge", subtitle: "A bar of the group's color along the pill's leading edge. Off, the pill is only its tint",
                            figure: AnyView(GroupStyleFigure(style: .colorPill, edge: state.groupsShowColorEdge, colors: state.palette))) {
                        Toggle("Color edge", isOn: Binding(
                            get: { state.groupsShowColorEdge },
                            set: { on in withAnimation(.ikago) { state.groupsShowColorEdge = on } }))
                            .labelsHidden().toggleStyle(.switch)
                    }
                }
            }
        }
    }
}
