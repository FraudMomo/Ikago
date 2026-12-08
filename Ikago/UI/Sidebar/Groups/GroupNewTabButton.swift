import SwiftUI

/// New Tab in Group (`BrowserCommands.newTab(inGroup:)`, as the group's menu): a small round plus at the end of a
/// group's sidebar header or Top Tabs chip while the pointer is over it. Live folders and the Agents group fill
/// themselves, so they have none.
struct GroupNewTabButton: View {
    let folder: TabFolder
    let ink: Color
    var size: CGFloat = AgentsHideButton.sidebarSize
    weak var commands: BrowserCommands?
    @State private var hovering = false

    /// Whether `folder` takes new tabs from here.
    static func applies(to folder: TabFolder) -> Bool { folder.live == nil && folder.role != .agents }

    /// Whether the header or chip is hovered: the pointer, or in a DEBUG driver run the step that pretends one.
    static func shows(hovering: Bool) -> Bool {
        #if DEBUG
        return hovering || AgentsHideProbe.shared.isGroupPlusForced
        #else
        return hovering
        #endif
    }

    var body: some View {
        Button { commands?.newTab(inGroup: folder.id) } label: {
            Image(systemName: MenuSymbol.newTab)
                .font(.system(size: max(9, size * 0.5), weight: .semibold))
                .foregroundStyle(ink.opacity(hovering ? 1 : 0.6))
                .frame(width: size, height: size)
                .background(Circle().fill(ink.opacity(hovering ? 0.14 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .help("New Tab in \(folder.name.isEmpty ? "Group" : folder.name)")
        .accessibilityLabel("New Tab in Group")
    }
}
