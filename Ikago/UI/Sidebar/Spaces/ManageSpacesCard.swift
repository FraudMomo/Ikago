import SwiftUI

/// Manage Spaces: every Space in order, for when the Spaces aren't icons in the sidebar (Top Tabs, a Spaces menu) or
/// several need sorting. Drag a row to reorder; on hover a row offers Edit and Delete; a click goes to that Space.
struct ManageSpacesCard: View {
    let state: BrowserState
    weak var commands: BrowserCommands?
    let close: () -> Void
    @State private var drag: SpaceDrag?

    private static let rowHeight: CGFloat = 40
    private static let rowSpacing: CGFloat = 2

    var body: some View {
        let colors = state.palette.card
        VStack(alignment: .leading, spacing: 14) {
            CardHeader("Spaces", subtitle: "Drag to change the order.", symbol: "square.stack", colors: colors, close: close)
            VStack(spacing: Self.rowSpacing) {
                ForEach(Array(state.spaces.enumerated()), id: \.element.id) { index, space in
                    ManageSpaceRow(space: space, state: state, commands: commands, colors: colors, dragging: drag?.id == space.id)
                        .frame(height: Self.rowHeight)
                        .spaceReorder(space.id, index: index, count: state.spaces.count, axis: .vertical,
                                      step: Self.rowHeight + Self.rowSpacing, drag: $drag, state: state)
                }
            }
            .padding(4)
            .modalInset(colors, radius: Radius.row)
            CardActions {
                Button { commands?.newSpace() } label: { Label("New Space", systemImage: "plus") }
                    .buttonStyle(InkButtonStyle(colors: colors))
                Button("Done", action: close).keyboardShortcut(.defaultAction)
                    .buttonStyle(InkButtonStyle(colors: colors, prominent: true))
            }
        }
        .modalCard(colors, width: 360)
        .onExitCommand(perform: close)
    }
}

/// A Space in Manage Spaces: its icon in its color, its name, what sets it apart (its own logins, its engine), and on
/// hover Edit and Delete.
private struct ManageSpaceRow: View {
    let space: SpaceProfile
    let state: BrowserState
    weak var commands: BrowserCommands?
    let colors: Palette
    let dragging: Bool
    @State private var hovering = false

    private var active: Bool { space.id == state.activeSpaceID }

    /// "Separate logins · Chromium", or nothing for a Space that shares logins and follows the default engine.
    private var detail: String? {
        let parts = [space.isolated ? "Separate logins" : nil, space.engine.map(\.title)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        // The row is a button (go to the Space) with Edit and Delete over its trailing end, so they take their own clicks.
        Button { withAnimation(.ikago) { state.switchSpace(space.id) } } label: { label }
            .buttonStyle(.plain)
            .overlay(alignment: .trailing) { trailing.padding(.trailing, 8) }
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(dragging ? ModalMetrics.card(colors) : hovering ? colors.hover : .clear)
                .shadow(color: .black.opacity(dragging ? 0.18 : 0), radius: 8, y: 3))
            .onHover { hovering = $0 }
            .contextMenu { SpaceContextMenu(space: space, state: state, commands: commands, managing: true) }
            .accessibilityLabel(space.name)
            .accessibilityValue(detail ?? "")
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var label: some View {
        let tint = Color(hex: colors.isDark ? space.resolvedColors.dark : space.resolvedColors.light)
        return HStack(spacing: 10) {
            SpaceIcon(icon: space.symbol, size: 12, weight: .medium)
                .foregroundStyle(colors.text.opacity(0.85))
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(tint))
                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(colors.text.opacity(0.08)))
            VStack(alignment: .leading, spacing: 1) {
                Text(space.name).font(.system(size: 13, weight: active ? .semibold : .regular)).foregroundStyle(colors.text)
                    .lineLimit(1)
                if let detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(colors.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 60)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var trailing: some View {
        if hovering && !dragging {
            HStack(spacing: 2) {
                RowButton(symbol: MenuSymbol.rename, label: "Edit Space", colors: colors) { commands?.editSpace(space.id) }
                RowButton(symbol: MenuSymbol.delete, label: "Delete Space", colors: colors) { commands?.deleteSpace(space.id) }
                    .disabled(state.spaces.count < 2)
            }
        } else if active {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(colors.secondary)
                .frame(width: 22).accessibilityLabel("Current Space")
        }
    }

    private struct RowButton: View {
        let symbol: String
        let label: String
        let colors: Palette
        let action: () -> Void
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            Button(action: action) {
                Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(hovering ? colors.text : colors.secondary)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? colors.hover : .clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(enabled ? 1 : 0.4)
            .onHover { hovering = $0 }
            .help(label).accessibilityLabel(label)
        }
    }
}
