import SwiftUI

/// One permission prompt: the site, what it asks for, and how long to allow it. Queued by the window, one site and tab
/// at a time (`BrowserWindowController.finishPermission`).
struct PermissionPromptItem: Identifiable, Equatable {
    let id = UUID()
    let origin: String
    var kinds: PermissionRequest.Kinds
    let tabID: String
    let isPrivate: Bool
}

/// The permission prompt, in the window over the page (never a separate sheet window). Fail-closed: only an Allow
/// grants; Don't Allow blocks the site, and Esc or the close button deny just this request. A private window offers
/// only Allow Once, since it keeps nothing.
struct PermissionPrompt: View {
    let item: PermissionPromptItem
    let state: BrowserState
    let onChoice: (PermissionChoice) -> Void

    var body: some View {
        if item.kinds.contains(.screen) { screenShare } else { permission }
    }

    /// Sharing the screen: asked every time and never saved. The two buttons open macOS's own picker of that kind.
    private var screenShare: some View {
        let colors = state.palette.card
        return VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: ScreenShareText.title(host: host), subtitle: "Then macOS lets you pick what to share",
                       colors: colors, close: { onChoice(.dismiss) }, closeLabel: "Not Now") {
                if let tab = state.tab(item.tabID) { FaviconView(tab: tab, size: 16) } else { CardSymbol(name: "globe", colors: colors) }
            }
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    choice(ScreenShareText.window, primary: true, colors: colors) { onChoice(.share(.window)) }
                    choice(ScreenShareText.screen, colors: colors) { onChoice(.share(.screen)) }
                }
                choice(ScreenShareText.decline, colors: colors) { onChoice(.dismiss) }
            }
            Text("Ikago asks every time. The site sees only what you pick.")
                .font(.system(size: 11.5)).foregroundStyle(colors.secondary)
        }
        .padding(ModalMetrics.padding)
        .frame(width: 360)
        .modalSurface(colors)
        .foregroundStyle(colors.text)
        .environment(\.colorScheme, colors.isDark ? .dark : .light)
        .onExitCommand { onChoice(.dismiss) }
    }

    private var permission: some View {
        let colors = state.palette.card
        return VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: host, subtitle: "wants to \(item.kinds.phrase)", colors: colors, close: { onChoice(.dismiss) }, closeLabel: "Not Now") {
                if let tab = state.tab(item.tabID) { FaviconView(tab: tab, size: 16) } else { CardSymbol(name: "globe", colors: colors) }
            }
            // What it asks for, one chip each, wrapping when there are many.
            FlowChips {
                ForEach(item.kinds.parts, id: \.rawValue) { kind in
                    HStack(spacing: 6) {
                        Image(systemName: Self.symbol(kind)).font(.system(size: 11, weight: .medium)).foregroundStyle(colors.text.opacity(0.75))
                        Text(Self.title(kind)).font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(Capsule().fill(ModalMetrics.field(colors)))
                }
            }
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    choice(PermissionGrant.visit.title, primary: true, colors: colors) { onChoice(.allow(.visit)) }
                    if !item.isPrivate { choice(PermissionGrant.day.title, colors: colors) { onChoice(.allow(.day)) } }
                }
                HStack(spacing: 6) {
                    if !item.isPrivate { choice(PermissionGrant.always.title, colors: colors) { onChoice(.allow(.always)) } }
                    choice("Don’t Allow", colors: colors) { onChoice(item.isPrivate ? .dismiss : .block) }
                }
            }
            Text(item.isPrivate ? "Private windows forget this when the tab leaves the site."
                 : "Change this any time from the site menu in the address bar.")
                .font(.system(size: 11.5)).foregroundStyle(colors.secondary)
        }
        .padding(ModalMetrics.padding)
        .frame(width: 360)
        .modalSurface(colors)
        .foregroundStyle(colors.text)
        .environment(\.colorScheme, colors.isDark ? .dark : .light)
        .onExitCommand { onChoice(.dismiss) }
        .animation(.ikagoQuick, value: item.kinds.rawValue)
    }

    private func choice(_ title: String, primary: Bool = false, colors: Palette, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity) }
            .buttonStyle(InkButtonStyle(colors: colors, prominent: primary))
    }

    private var host: String { URLComponents(string: item.origin)?.host ?? item.origin }

    static func title(_ kind: PermissionRequest.Kinds) -> String { kind.title }
    static func symbol(_ kind: PermissionRequest.Kinds) -> String { kind.info?.symbol ?? "hand.raised.fill" }
}

/// Chips laid out in rows, wrapping to the next when one doesn't fit.
private struct FlowChips: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }
    private func arrange(width: CGFloat, subviews: Subviews) -> [(items: [Int], y: CGFloat, width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], y: CGFloat, width: CGFloat, height: CGFloat)] = []
        var items: [Int] = [], x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !items.isEmpty, x + size.width > width {
                rows.append((items, y, x - spacing, height))
                y += height + spacing; items = []; x = 0; height = 0
            }
            items.append(index); x += size.width + spacing; height = max(height, size.height)
        }
        if !items.isEmpty { rows.append((items, y, x - spacing, height)) }
        return rows
    }
}
