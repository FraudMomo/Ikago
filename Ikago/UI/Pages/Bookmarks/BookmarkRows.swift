import SwiftUI

/// One row of the Bookmarks page's list, a folder or a bookmark: a pick mark while selecting, a menu with its actions
/// that shows on hover (the same menu a right-click opens), and a hover fill.
struct BookmarkListRow<Leading: View, Actions: View>: View {
    let title: String
    let detail: String
    let palette: Palette
    /// Pick marks show while selecting.
    let picking: Bool
    let picked: Bool
    /// A folder opens: it has a chevron.
    var opens = false
    let action: () -> Void
    @ViewBuilder let leading: Leading
    @ViewBuilder let actions: Actions
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 12) {
                    if picking {
                        Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 15))
                            .foregroundStyle(picked ? palette.accent : palette.tertiary)
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                    leading
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).fadeTruncated()
                        Text(detail).font(.caption).foregroundStyle(.secondary).fadeTruncated()
                    }
                    Spacer(minLength: 4)
                }
                .padding(.vertical, 16).padding(.leading, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu { actions } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
                    .chromeHover(RoundedRectangle(cornerRadius: Radius.control, style: .continuous), palette, glass: false)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .opacity(hovering ? 1 : 0)
            .help("More actions")
            .accessibilityLabel("More actions for \(title)")
            .padding(.horizontal, 4)
            if opens {
                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(.tertiary).padding(.trailing, 16)
            } else {
                Color.clear.frame(width: 12, height: 1)
            }
        }
        .chromeHover(Rectangle(), palette, glass: false)
        .tabSelectionTint(picked, colors: palette)
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    /// "Empty", "5 bookmarks", "2 folders, 5 bookmarks".
    static func folderDetail(bookmarks: Int, folders: Int) -> String {
        let parts = [(folders, "folder"), (bookmarks, "bookmark")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return parts.isEmpty ? "Empty" : parts.joined(separator: ", ")
    }
}

/// The folders from the Bookmarks Bar down to the one shown, each a way back to it.
struct BookmarkBreadcrumb: View {
    let state: BrowserState
    let folderID: String
    let go: (String?) -> Void

    var body: some View {
        let path = state.bookmarkFolderLineage(folderID).reversed().compactMap { id in state.bookmarkFolders.first { $0.id == id } }
        OverflowScroll(focus: AnyHashable(folderID)) {
            HStack(spacing: 2) {
                crumb("Bookmarks Bar", id: nil)
                ForEach(path) { folder in
                    Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.tertiary)
                    if folder.id == folderID {
                        Text(folder.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).padding(.horizontal, 6)
                            .id(AnyHashable(folder.id)).accessibilityAddTraits(.isHeader)
                    } else {
                        crumb(folder.name, id: folder.id)
                    }
                }
            }
        }
    }

    private func crumb(_ name: String, id: String?) -> some View {
        Button { go(id) } label: {
            Text(name).font(.system(size: 13)).foregroundStyle(state.palette.secondary).lineLimit(1)
                .padding(.horizontal, 6).frame(height: 24).contentShape(Rectangle())
                .chromeHover(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous), state.palette, glass: false)
        }
        .buttonStyle(.plain).id(AnyHashable(id ?? ""))
        .help("Go to \(name)").accessibilityLabel("Go to \(name)").recordLayout("bookmark-crumb-\(id ?? "bar")")
    }
}
