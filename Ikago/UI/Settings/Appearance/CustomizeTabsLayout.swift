import SwiftUI

/// Settings ▸ Layout ▸ Buttons in Top Tabs, drawn as the window is: the tab row on the window's surface (with a place
/// for controls at its start and far end), the icon sidebar
/// (the rail) down its left with a place for controls at its top and foot, and the page's card running to the window's
/// edges with the toolbar as its top (left, right, and inside the address field). Each place takes controls by drag, like
/// the Sidebar layout's mockup.
struct TabsMockup: View {
    let state: BrowserState
    let colors: Palette

    private let railWidth: CGFloat = 46

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                TrafficLights().padding(.trailing, 12)
                // The row's start and far end take controls too (the hidden groups' button lives at its start).
                ZoneView(zone: .tabRowLeading, state: state, colors: colors).padding(.trailing, 6)
                MockTab(active: true, colors: colors)
                MockTab(active: false, colors: colors)
                Image(systemName: "plus").font(.system(size: 9, weight: .medium)).foregroundStyle(colors.tertiary).padding(.leading, 12)
                Spacer(minLength: 8)
                ZoneView(zone: .tabRowTrailing, state: state, colors: colors)
            }
            .padding(.horizontal, 10)
            .frame(height: SidebarTopTabs.tabHeight)
            .background(alignment: .bottom) { PageCardTopEdge(color: colors.ring).padding(.leading, railWidth) }
            HStack(alignment: .top, spacing: 0) {
                rail
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        ZoneView(zone: .toolbarLeading, state: state, colors: colors)
                        Spacer(minLength: 4)
                        AddressChip(state: state, colors: colors).frame(maxWidth: 260)
                        Spacer(minLength: 4)
                        ZoneView(zone: .toolbarTrailing, state: state, colors: colors)
                    }
                    .padding(6)
                    .frame(height: CGFloat(state.tabsToolbarHeight) + 8)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 190)
                // The card's corner beside the rail rounds, as in the window (`topTabsCardCorner`).
                .background(UnevenRoundedRectangle(topLeadingRadius: Radius.control, style: .continuous).fill(colors.tabSheet))
            }
        }
        .background(colors.panel.opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .help("Top Tabs window")
    }

    /// The icon sidebar: controls at its top, under the traffic lights' row, then the pins and groups, and at its foot.
    private var rail: some View {
        VStack(spacing: 6) {
            ZoneView(zone: .railTop, state: state, colors: colors, vertical: true)
            ForEach(0..<3, id: \.self) { i in
                RoundedRectangle(cornerRadius: Radius.inner).fill(i == 0 ? colors.selected : colors.hover).frame(width: 22, height: 22)
            }
            Spacer(minLength: 0)
            ZoneView(zone: .rail, state: state, colors: colors, vertical: true)
        }
        .padding(.vertical, 6)
        .frame(width: railWidth)
        .frame(maxHeight: .infinity)
        .help("Icons-only sidebar")
    }
}

/// A tab in the mockup's row: a favicon and a title as lines. The active tab is the card's folder tab.
private struct MockTab: View {
    let active: Bool
    let colors: Palette

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(colors.tertiary).frame(width: 10, height: 10)
            Capsule().fill(active ? colors.secondary : colors.tertiary).frame(width: 40, height: 4)
        }
        .frame(width: 90, height: SidebarTopTabs.tabHeight)
        .background {
            if active {
                AttachedTabShape().fill(colors.tabSheet)
                AttachedTabOutline().stroke(colors.ring, lineWidth: PageCardEdge.width).padding(PageCardEdge.width / 2)
            }
        }
    }
}

/// What a dragged control carries: the item, and the place it came from (none from Available).
enum ChipPayload {
    static func make(_ item: ChromeItem, from zone: ChromeZone) -> String { "\(item.rawValue)@\(zone.rawValue)" }

    static func parse(_ text: String) -> (ChromeItem, ChromeZone?)? {
        let parts = text.split(separator: "@", maxSplits: 1).map(String.init)
        guard let item = parts.first.flatMap(ChromeItem.init(rawValue:)) else { return nil }
        return (item, parts.count > 1 ? ChromeZone(rawValue: parts[1]) : nil)
    }
}
