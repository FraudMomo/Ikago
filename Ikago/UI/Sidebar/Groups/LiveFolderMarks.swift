import SwiftUI

/// What a live folder shows besides its name: a warning when its last refresh failed (the tooltip says why), and how many of
/// its items are unread. Nothing for a plain group.
struct LiveFolderMarks: View {
    let folder: TabFolder
    let state: BrowserState
    let colors: Palette

    var body: some View {
        if folder.live != nil {
            let unread = state.unreadCount(in: folder)
            HStack(spacing: 5) {
                if state.liveFolders.errors[folder.id] != nil {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(colors.attention)
                        .accessibilityLabel("Couldn’t refresh")
                        .recordLayout("live-warning-\(folder.id)")
                }
                if unread > 0 { AttentionBadge(attention: .count(unread)).recordLayout("live-unread-\(folder.id)") }
            }
        }
    }
}
