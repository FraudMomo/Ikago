import SwiftUI

/// New Tab in Group (`BrowserCommands.newTab(inGroup:)`, as the group's menu): a small round plus at the end of a
/// open group's sidebar header or Top Tabs chip while the pointer is over it, muted until the pointer reaches it. Live folders and the Agents group fill
/// themselves, so they have none.
struct GroupNewTabButton: View {
    let folder: TabFolder
    let ink: Color
    var size: CGFloat = AgentsHideButton.sidebarSize
    weak var commands: BrowserCommands?
    /// The pointer on the plus: the chip or header that shows it keeps it while the pointer is on it, not only on itself.
    var onHover: ((Bool) -> Void)? = nil
    @State private var hovering = false

    /// How much an open group's Top Tabs chip widens for the plus: its slot keeps this room spare, so nothing moves.
    static let chipRoom: CGFloat = 12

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
                .font(.system(size: max(9, size * 0.48), weight: .medium))
                .foregroundStyle(ink.opacity(hovering ? 0.9 : 0.45))
                .frame(width: size, height: size)
                .background(Circle().fill(ink.opacity(hovering ? 0.1 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0; onHover?($0) }
        // Gone from under the pointer (a drag began): nothing hovers it any more.
        .onDisappear { if hovering { hovering = false; onHover?(false) } }
        .animation(.ikagoQuick, value: hovering)
        .help("New Tab in \(folder.name.isEmpty ? "Group" : folder.name)")
        .accessibilityLabel("New Tab in Group")
    }
}
