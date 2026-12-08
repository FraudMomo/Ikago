import Observation
import SwiftUI

/// ikago://notes: every note as a post-it on a board. Search them, filter by Space, site or `#tag`, open the page one was
/// written on and edit in place. Stuck notes, quick notes and the board's own notes are the same notes (`NotesStore`).
struct NotesPage: View {
    let state: BrowserState
    weak var commands: BrowserCommands?
    var tabID: String? = nil
    @State private var filter = NoteFilter()
    @State private var allSpaces = false
    @State private var editingID: String?

    /// The Space this Notes tab belongs to: its notes are the ones the page opens on.
    private var space: SpaceProfile { state.tab(tabID ?? "").flatMap { tab in state.spaces.first { $0.id == tab.spaceID } } ?? state.activeSpace }

    var body: some View {
        let colors = state.palette
        let store = NotesStore.store(for: state)
        PageScaffold(title: "Notes", colors: colors, subtitle: state.isPrivate ? "Gone when this private window closes" : "Private to this browser",
                     trailing: AnyView(newNote(store, colors)), maxWidth: 1080) {
            if !store.loaded || store.error != nil {
                loadState(store)
            } else {
                board(store, colors)
            }
        }
    }

    // MARK: Board

    private func board(_ store: NotesStore, _ colors: Palette) -> some View {
        var active = filter
        active.space = allSpaces ? nil : space.id
        let scoped = NoteFilter(space: active.space).apply(to: store.notes)
        let shown = active.apply(to: store.notes)
        return VStack(alignment: .leading, spacing: 14) {
            controls(scoped, colors)
            let tags = NoteFilter.tags(in: scoped)
            if !tags.isEmpty { tagRow(tags, colors) }
            if shown.isEmpty {
                EmptyNote(symbol: "note.text", text: scoped.isEmpty ? (allSpaces ? "No notes yet" : "No notes in \(space.name) yet") : "No matching notes")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 340), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(shown) { note in
                        NoteCard(note: note, store: store, space: allSpaces && state.spaces.count > 1 ? spaceProfile(note.space) : nil,
                                 editingID: $editingID, pick: { filter.tag = $0 }, commands: commands)
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }
                }
                .animation(.ikago, value: shown.map(\.id))
            }
        }
    }

    private func controls(_ scoped: [Note], _ colors: Palette) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(colors.secondary)
                TextField("Search notes", text: $filter.query).textFieldStyle(.plain).font(.system(size: 13))
                    .accessibilityLabel("Search notes")
                if !filter.query.isEmpty {
                    Button { filter.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(colors.tertiary) }
                        .buttonStyle(.plain).help("Clear Search").accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12).frame(height: 32)
            .background(Capsule().fill(Color.primary.opacity(0.05)))
            if state.spaces.count > 1 {
                Picker("Show", selection: $allSpaces) {
                    Text(space.name).tag(false)
                    Text("All Spaces").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize().help("Notes of this Space, or of every Space")
            }
            let sites = NoteFilter.sites(in: scoped)
            if !sites.isEmpty { siteMenu(sites, colors) }
        }
    }

    private func siteMenu(_ sites: [String], _ colors: Palette) -> some View {
        Menu {
            Button("All Sites") { filter.site = nil }
            Divider()
            ForEach(sites, id: \.self) { site in
                Button(AddressResolver.hostname(site)) { filter.site = site }
            }
        } label: {
            Text(filter.site.map(AddressResolver.hostname) ?? "All Sites").font(.system(size: 13, weight: .medium)).foregroundStyle(colors.text)
                .lineLimit(1).padding(.horizontal, 14).frame(height: 32)
                .background(Capsule().fill(Color.primary.opacity(filter.site == nil ? 0.05 : 0.12)))
                .contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Show the notes of one site")
        .accessibilityLabel("Filter by site")
    }

    private func tagRow(_ tags: [String], _ colors: Palette) -> some View {
        OverflowScroll {
            HStack(spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    TagChip(tag: tag, selected: filter.tag == tag, colors: colors) { filter.tag = filter.tag == tag ? nil : tag }
                }
            }
        }
    }

    private func newNote(_ store: NotesStore, _ colors: Palette) -> some View {
        Button {
            let note = store.add(Note(space: space.id.uuidString))
            filter.query = ""; filter.tag = nil; filter.site = nil
            editingID = note.id
        } label: {
            Label("New Note", systemImage: "plus").font(.system(size: 13, weight: .medium)).foregroundStyle(colors.text)
                .padding(.horizontal, 14).frame(height: 32)
                .background(Capsule().fill(Color.primary.opacity(0.05)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).disabled(!store.loaded || store.error != nil).help("Write a New Note")
    }

    private func loadState(_ store: NotesStore) -> some View {
        HStack(spacing: 10) {
            Text(store.error ?? "Loading notes…").font(.system(size: 12)).foregroundStyle(.secondary)
            if store.error != nil { Button("Retry") { store.retry() }.controlSize(.small) }
        }.frame(maxWidth: .infinity, minHeight: 160)
    }

    private func spaceProfile(_ id: String?) -> SpaceProfile? { state.spaces.first { $0.id.uuidString == id } }
}

/// A `#tag` filter on the Notes page.
private struct TagChip: View {
    let tag: String
    let selected: Bool
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text("#\(tag)").font(.system(size: 12, weight: .medium)).foregroundStyle(selected ? colors.accent : colors.text)
                .padding(.horizontal, 10).frame(height: 24)
                .background(Capsule().fill(selected ? colors.accent.opacity(0.15) : Color.primary.opacity(hovering ? 0.1 : 0.05)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .help(selected ? "Show All Notes" : "Show Notes Tagged #\(tag)")
        .accessibilityLabel("Tag \(tag)").accessibilityAddTraits(selected ? .isSelected : [])
    }
}
