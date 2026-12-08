import SwiftUI

/// The Tab Groups control (Customize): the Space's hidden groups to show again, then the others to go to. It shows
/// wherever it is placed; while groups are hidden and it isn't placed, the sidebar's bottom bar and the icon rail's foot
/// show it anyway, so a hidden group is never out of reach. The tab row has its own copy (`HiddenGroupsButton`).
struct TabGroupsButton: View {
    let state: BrowserState
    let colors: Palette
    var size: CGFloat = 28
    weak var commands: BrowserCommands?

    var body: some View {
        let hidden = state.closedFolders
        Menu {
            TabGroupsMenu(state: state, commands: commands)
        } label: {
            Image(systemName: ChromeItem.tabGroups.symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(colors.glass ? colors.text.opacity(0.85) : colors.secondary)
                .frame(width: size, height: size)
                .overlay(alignment: .topTrailing) {
                    if !hidden.isEmpty {
                        Text("\(hidden.count)").font(.system(size: 8.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(colors.secondary)
                            .padding(.horizontal, 3).frame(minWidth: 12, minHeight: 12)
                            .background(Capsule().fill(colors.text.opacity(0.1)))
                            .offset(x: 2, y: -1)
                    }
                }
                // A menu's label: glass under it doesn't see the pointer, so the fill shows on glass too.
                .chromeHover(Circle(), colors, glass: false)
                .contentShape(Circle()).glassControl(Circle(), colors)
                .namedRailControl(colors)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help(hidden.isEmpty ? "Tab Groups" : "Tab Groups · \(hidden.count) hidden")
        .accessibilityLabel(hidden.isEmpty ? "Tab Groups" : "Tab Groups, \(hidden.count) hidden")
    }
}

/// The menu itself: hidden groups (each to show again, or all of them), then the shown groups (choosing one goes to its
/// first tab, or Hide All). Hide All hides each as its own Hide does, and the Agents group as its own menu does (its
/// agents keep working).
struct TabGroupsMenu: View {
    let state: BrowserState
    weak var commands: BrowserCommands?

    var body: some View {
        let hidden = state.closedFolders
        let shown = state.listedFolders
        if !hidden.isEmpty {
            Section("Hidden Groups") {
                ForEach(hidden) { folder in
                    let count = state.tabs(inSubtree: folder).count
                    MenuButton("\(folder.name.isEmpty ? "Group" : folder.name) (\(count) \(count == 1 ? "tab" : "tabs"))", MenuSymbol.show) {
                        withAnimation(.ikagoQuick) { state.reopenFolder(folder.id) }
                    }
                }
                if hidden.count > 1 {
                    MenuButton("Show All", MenuSymbol.show) { withAnimation(.ikagoQuick) { for folder in hidden { state.reopenFolder(folder.id, selecting: false) } } }
                }
            }
        }
        if !shown.isEmpty {
            Section("Groups") {
                ForEach(shown) { folder in
                    MenuButton(folder.name.isEmpty ? "Group" : folder.name, MenuSymbol.group) {
                        guard let first = state.tabs(inSubtree: folder).first else { return }
                        withAnimation(.ikago) { state.select(first.id) }
                    }
                    .disabled(state.tabs(inSubtree: folder).isEmpty)
                }
                MenuButton("Hide All", MenuSymbol.hide) { withAnimation(.ikagoQuick) { Self.hideAll(shown, state: state, commands: commands) } }
            }
        }
        if hidden.isEmpty && shown.isEmpty {
            Text("No Groups in This Space")
        }
        if !state.isPrivate {
            Divider()
            MenuButton("New Live Folder…", MenuSymbol.liveFolder) { commands?.newLiveFolder() }
        }
    }

    static func hideAll(_ groups: [TabFolder], state: BrowserState, commands: BrowserCommands?) {
        for folder in groups {
            if folder.id == state.agentsFolder?.id { state.hideAgentsFolder() }
            else if let commands { commands.hideGroup(folder.id) }
            else { state.hideFolder(folder.id) }
        }
    }
}
