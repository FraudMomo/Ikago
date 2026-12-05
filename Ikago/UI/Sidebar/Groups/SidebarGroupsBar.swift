import SwiftUI

/// The bar between the essentials and the groups. While the pointer is over it: Fold or Unfold every group of the Space;
/// Tuck Groups Away, which leaves only the pins and the tabs in the list (the groups' pages keep running, and the line
/// above New Tab brings them back); and Hide All Groups, which hides each group as its own Hide does (they come back from
/// the Tab Groups menu). While they are tucked away there is no bar: the line above New Tab says so (`OutlineNewTabRow`).
struct SidebarGroupsBar: View {
    let state: BrowserState
    weak var commands: BrowserCommands?
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = state.palette
        shownBar(colors)
        .padding(.leading, 10).padding(.trailing, 3)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .sidebarHover($hovering)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: shows)
    }

    /// The pointer is over the bar (or, in a DEBUG driver run, the step that pretends it is).
    private var shows: Bool {
        #if DEBUG
        return hovering || AgentsHideProbe.shared.isBarForced
        #else
        return hovering
        #endif
    }

    private func shownBar(_ colors: Palette) -> some View {
        let open = state.anySpaceGroupOpen
        return HStack(spacing: 0) {
            Text("Groups").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(colors.tertiary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            BarButton(symbol: open ? "arrow.down.and.line.horizontal.and.arrow.up" : "arrow.up.and.line.horizontal.and.arrow.down",
                      label: open ? "Fold Groups" : "Unfold Groups", colors: colors) {
                withAnimation(reduceMotion ? nil : .groupDisclosure) { state.setSpaceGroupsOpen(!open) }
            }
            BarButton(symbol: "eye.slash", label: "Tuck Groups Away", colors: colors) {
                withAnimation(reduceMotion ? nil : .ikago) { state.setSpaceGroupsHidden(true) }
            }
            BarButton(symbol: "xmark", label: "Hide All Groups", colors: colors) {
                withAnimation(reduceMotion ? nil : .ikagoQuick) { TabGroupsMenu.hideAll(state.listedFolders, state: state, commands: commands) }
            }
        }
        .opacity(shows ? 1 : 0)
    }

    /// A small icon button of the bar, its label as tooltip.
    private struct BarButton: View {
        let symbol: String
        let label: String
        let colors: Palette
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                Image(systemName: symbol).font(.system(size: 10, weight: .medium))
                    .foregroundStyle(hovering ? colors.text : colors.secondary)
                    .frame(width: 20, height: 14)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(hovering ? colors.hover : .clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(label).accessibilityLabel(label)
        }
    }
}
