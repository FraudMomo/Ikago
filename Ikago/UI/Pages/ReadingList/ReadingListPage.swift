import SwiftUI

/// ikago://reading-list: pages saved to read later, unread first, then those read. Clicking one opens it in a new tab and
/// marks it read; its menu (on hover or right-click) marks it read or unread, copies its address or removes it.
struct ReadingListPage: View {
    let state: BrowserState
    weak var commands: BrowserCommands?
    @State private var query = ""
    @State private var showsRead = true

    private var matches: [ReadingItem] {
        guard !query.isEmpty else { return state.readingList }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return state.readingList.filter { $0.title.range(of: query, options: options) != nil || $0.url.range(of: query, options: options) != nil }
    }

    var body: some View {
        let items = matches
        let unread = items.filter { $0.read == nil }, read = items.filter { $0.read != nil }
        return PageScaffold(title: "Reading List", colors: state.palette,
                            subtitle: state.readingList.isEmpty ? nil : "\(state.unreadCount) unread",
                            trailing: AnyView(TextField("Search reading list", text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 240))) {
            VStack(alignment: .leading, spacing: 28) {
                if items.isEmpty {
                    EmptyNote(symbol: "eyeglasses", text: query.isEmpty
                              ? "Save pages to read later with Bookmarks ▸ Add to Reading List (⌥⇧⌘D)" : "No matches")
                }
                if !unread.isEmpty {
                    PageSection(title: "Unread") { rows(unread) }
                }
                if !read.isEmpty {
                    PageSection(title: "Read", footer: "Saved on this Mac and shared by your windows and Spaces.") {
                        if showsRead { rows(read) }
                        Button(showsRead ? "Hide Read Pages" : "Show \(read.count) Read") { withAnimation(.ikagoQuick) { showsRead.toggle() } }
                            .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(state.palette.accent)
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                }
            }
        }
    }

    private func rows(_ items: [ReadingItem]) -> some View {
        ForEach(items) { item in
            VStack(spacing: 0) {
                BookmarkListRow(title: item.title.isEmpty ? OmniboxURL.display(item.url) : item.title, detail: detail(item),
                                palette: state.palette, picking: false, picked: false,
                                action: { open(item) },
                                leading: {
                                    FaviconView(pageURL: item.url, iconURL: item.favicon)
                                        .overlay(alignment: .topLeading) {
                                            if item.read == nil {
                                                Circle().fill(state.palette.accent).frame(width: 7, height: 7).offset(x: -10, y: 5)
                                                    .accessibilityLabel("Unread")
                                            }
                                        }
                                },
                                actions: { menu(item) })
                PageDivider()
            }
            .help("\(item.title)\n\(item.url)")
            .contextMenu { menu(item) }
        }
    }

    private func detail(_ item: ReadingItem) -> String {
        let site = OmniboxURL.display(item.url)
        let added = Date(timeIntervalSince1970: item.added).formatted(.relative(presentation: .named))
        return "\(site) · added \(added)"
    }

    @ViewBuilder private func menu(_ item: ReadingItem) -> some View {
        Button("Open in New Tab") { open(item) }
        Button(item.read == nil ? "Mark as Read" : "Mark as Unread") { withAnimation(.ikagoQuick) { state.setRead(item.id, item.read == nil) } }
        Button("Copy Address") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.url, forType: .string)
        }
        Divider()
        Button("Remove from Reading List", role: .destructive) { withAnimation(.ikagoQuick) { state.removeFromReadingList([item.id]) } }
    }

    private func open(_ item: ReadingItem) {
        state.setRead(item.id, true)
        commands?.open(item.url, inNewTab: true)
    }
}
