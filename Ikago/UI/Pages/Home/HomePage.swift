import AppKit
import SwiftUI

/// ikago://home, the new-tab page when new tabs open Ikago Home (`NewTabMode.home`), after Safari's Start Page: your
/// bookmarks as a grid of tiles, folders as tiles you open in place, then the pages you visit most. A click opens the
/// page in this tab, ⌘-click in a new one. Customize chooses the sections and what new tabs open.
struct HomePage: View {
    let state: BrowserState
    weak var commands: BrowserCommands?
    /// This page's tab: its search field is the command bar while that tab is active.
    var tabID: String? = nil
    /// The bookmark folder shown, nil for the top level.
    @State private var folderID: String?
    /// The last folder move went into a folder (tiles slide in from the right) rather than back out.
    @State private var folderDeeper = true
    /// Bumped when the background image is replaced.
    @State private var imageVersion = 0
    /// Moving bookmarks and folders around the grid.
    @State private var reorder = BookmarkReorder(layout: .grid)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Over the photo of the day the page's ink is light, whatever the mode: the photo is under a dark wash.
        let photo = photoOn ? HomePhoto.shared : nil
        let showsPhoto = photo?.image != nil
        // Over a colour of the person's the ink is whatever reads on that colour, not the window's mode: white text on a
        // white Home in dark mode left only the favicons showing.
        let colors = showsPhoto ? state.palette.overPhoto
            : backgroundColor.map { Palette(state.palette, over: NSColor(hex: $0)) } ?? state.palette
        // Over a picture the field, the tiles and the names are frosted, so a busy photo never washes them out.
        let frost: ColorScheme? = showsPhoto ? .dark : pictured ? (colors.isDark ? .dark : .light) : nil
        GeometryReader { geometry in
            let width = max(0, min(760, geometry.size.width - 64))
            // With no tiles to show, the search (and the greeting) sit in the middle of the page, a little above it.
            let centered = !hasSections
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 40) {
                    VStack(spacing: 20) {
                        if showsGreeting && !greetingBelow { HomeGreetingLine(colors: colors, name: HomeGreeting.name(for: state.browserPreferences)) }
                        search(colors).zIndex(1)
                        if showsGreeting && greetingBelow { HomeGreetingLine(colors: colors, name: HomeGreeting.name(for: state.browserPreferences)) }
                    }
                    .zIndex(1)
                    if hasSections {
                        VStack(alignment: .leading, spacing: 32) {
                            ForEach(sectionOrder, id: \.self) { kind in
                                switch kind {
                                case .favorites: if showsFavorites { favorites(colors).zIndex(1) }  // a dragged tile passes over the other
                                case .frequent: if showsFrequent, !frequent.isEmpty { frequentSection(colors) }
                                }
                            }
                        }
                        .homePanel(colors)
                    }
                }
                .frame(width: width, alignment: .leading)
                .padding(.top, centered ? 48 : max(48, geometry.size.height * 0.18))
                .padding(.bottom, centered ? max(72, geometry.size.height * 0.2) : 72)
                .frame(maxWidth: .infinity)  // the scroll view's width, so a scroll bar that takes room stays on the page
                .frame(minHeight: centered ? geometry.size.height : nil)
            }
            .dragAutoscroll(reorder.autoscroll)
            .environment(\.homeFrost, frost)
            .overlay(alignment: .bottomTrailing) { customize(colors).padding(16).environment(\.homeFrost, frost) }
            .overlay(alignment: .bottom) {
                // Clear of the photo's credit on the left and Customize on the right.
                if showsQuote, geometry.size.width > 520 {
                    HomeQuoteLine(colors: colors)
                        .frame(maxWidth: min(560, geometry.size.width - 440))
                        .padding(.bottom, 24)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if showsPhoto, let credit = photo?.credit {
                    HomePhotoCredit(credit: credit) { commands?.openInNewTab($0.absoluteString) }
                        .frame(maxWidth: max(0, geometry.size.width - 96), alignment: .leading)
                        .padding(.leading, 18).padding(.bottom, 25)
                        .transition(.opacity)
                }
            }
            // A click on the page away from the search and the tiles ends the search.
            .background(HomeBackdrop(state: state, version: imageVersion).contentShape(Rectangle())
                .onTapGesture { docked?.onDismiss() })
        }
        .animation(reduceMotion ? nil : .homePhoto, value: photoOn ? HomePhoto.shared.version : -1)
        .onChange(of: state.bookmarkFolders) { if let folderID, !state.bookmarkFolders.contains(where: { $0.id == folderID }) { self.folderID = nil } }
        // A private window shows the photo that is there; only a regular window may fetch one.
        .onAppear { if !state.isPrivate { HomePhoto.shared.attach() } }
        .onDisappear { if !state.isPrivate { HomePhoto.shared.detach() } }
        .task(id: photoOn) { if photoOn { HomePhoto.shared.update(enabled: true, mayFetch: !state.isPrivate) } }
    }

    private var photoOn: Bool { state.browserPreferences.homePhoto == true }
    private var showsFavorites: Bool { state.browserPreferences.homeShowsFavorites ?? true }
    private var showsFrequent: Bool { state.browserPreferences.homeShowsFrequent ?? true }
    private var hasSections: Bool { showsFavorites || (showsFrequent && !frequent.isEmpty) }
    private var showsGreeting: Bool { state.browserPreferences.homeGreeting == true }
    private var greetingBelow: Bool { state.browserPreferences.homeGreetingBelow == true }
    private var customGreetingName: String { state.browserPreferences.homeGreetingName ?? "" }
    private var showsQuote: Bool { state.browserPreferences.homeQuote == true }

    private enum GreetingNameChoice: Hashable { case mac, custom, none }

    /// What the greeting's name is now: none, the one typed (an empty one counts as the Mac's), or the Mac's.
    private var greetingNameChoice: GreetingNameChoice {
        if state.browserPreferences.homeGreetingHidesName == true { return .none }
        return customGreetingName.isEmpty ? .mac : .custom
    }

    private func greetingName(_ choice: GreetingNameChoice) -> Binding<Bool> {
        Binding(get: { greetingNameChoice == choice }, set: { _ in chooseGreetingName(choice) })
    }

    private func chooseGreetingName(_ choice: GreetingNameChoice) {
        switch choice {
        case .mac:
            state.browserPreferences.homeGreetingName = nil
            state.browserPreferences.homeGreetingHidesName = nil
        case .none:
            state.browserPreferences.homeGreetingName = nil
            state.browserPreferences.homeGreetingHidesName = true
        case .custom:
            guard let window = (commands as? BrowserWindowController)?.window else { return }
            Task { await HomeGreeting.askName(in: window, state: state) }
        }
    }

    /// The pages visited most, one per address, web pages only.
    private var frequent: [Visit] {
        var seen = Set<String>()
        return state.history
            .filter { AddressResolver.isWebURL($0.url) }
            .sorted { ($0.visits ?? 1, $0.time) > ($1.visits ?? 1, $1.time) }
            .filter { seen.insert(OmniboxURL.key($0.url)).inserted }
            .prefix(12).map { $0 }
    }

    // MARK: Sections

    /// The window's command bar while it edits this tab: it sits here, in the search field's place.
    private var docked: CommandPaletteModel? {
        guard let controller = commands as? BrowserWindowController, controller.chrome.showPalette,
              controller.palette.docksInHome, tabID != nil, state.activeTabID == tabID else { return nil }
        return controller.palette
    }

    /// The search field: the command bar itself while it edits this tab (focused when the tab opens), else a quiet field
    /// that opens it. Its suggestions hang over the tiles below.
    private func search(_ colors: Palette) -> some View {
        searchButton(colors)
            .opacity(docked == nil ? 1 : 0)
            .overlay(alignment: .top) {
                if let palette = docked {
                    CommandPaletteView(model: palette, colors: colors, commands: commands, docked: true)
                        .frame(maxWidth: 600)
                }
            }
            .frame(maxWidth: .infinity)
    }

    /// A quiet field that opens the command bar here, for starting with the keyboard or the pointer.
    private func searchButton(_ colors: Palette) -> some View {
        Button { commands?.showCommandPalette(newTab: false) } label: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .regular)).frame(width: 24)
                Text("Search or enter address").font(.system(size: CommandPaletteView.fontSize))
                Spacer()
                Text("⌘L").font(.system(size: 12, weight: .medium)).foregroundStyle(colors.tertiary)
            }
            .foregroundStyle(colors.secondary)
            .padding(.leading, 18).padding(.trailing, 16).frame(height: CommandPaletteView.fieldHeight)
            .homeFrosted(RoundedRectangle(cornerRadius: Radius.bar, style: .continuous), colors: colors, tint: 0.06)
            .contentShape(RoundedRectangle(cornerRadius: Radius.bar, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
    }

    private func frequentSection(_ colors: Palette) -> some View {
        HomeSection(kind: .frequent, title: "Frequently Visited", colors: colors, order: sectionMove,
                    frequentFirst: sectionOrder.first == .frequent) {
            TileGrid {
                ForEach(frequent, id: \.url) { visit in
                    HomeTile(title: visit.title.isEmpty ? AddressResolver.hostname(visit.url) : visit.title, colors: colors) {
                        FaviconView(pageURL: visit.url, size: 28)
                    } open: { open(visit.url) }
                    .contextMenu { pageMenu(visit.url) }
                }
            }
        }
    }

    @ViewBuilder private func favorites(_ colors: Palette) -> some View {
        let folders = state.bookmarkChildren(of: folderID)
        let marks = state.bookmarks(in: folderID)
        let folder = folderID.flatMap { id in state.bookmarkFolders.first { $0.id == id } }
        HomeSection(kind: .favorites, title: folder?.name ?? "Favorites", colors: colors, order: sectionMove,
                    frequentFirst: sectionOrder.first == .frequent,
                    back: folder.map { current in { show(current.parentID, deeper: false) } },
                    backDrop: (state, folder?.parentID), reorder: reorder) {
            // The folder's tiles slide in from the side they come from, over the ones leaving.
            ZStack(alignment: .topLeading) {
                Group {
                    if folders.isEmpty && marks.isEmpty {
                        HStack(spacing: 6) {
                            Text(folderID == nil ? "Bookmarks you save show here." : "This folder is empty.")
                                .foregroundStyle(pictured ? colors.secondary : colors.tertiary)
                            if folderID == nil {
                                Button("Import Bookmarks…") {
                                    state.pendingSettingsSection = "Import"
                                    commands?.openPage(.settings)
                                }
                                .buttonStyle(.plain).foregroundStyle(colors.secondary)
                            }
                        }
                        .font(.system(size: 13))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        // Drag a tile to a new place, onto a folder to put it inside, or onto the heading to move it up.
                        TileGrid {
                            ForEach(folders) { child in
                                HomeTile(title: child.name, colors: colors) {
                                    FolderPreview(icons: state.bookmarks(in: child.id).prefix(4).map { ($0.url, $0.favicon) }, colors: colors)
                                } open: {
                                    show(child.id, deeper: true)
                                }
                                .contextMenu {
                                    MenuButton("Open All in New Tabs", MenuSymbol.openInTab) { for mark in state.bookmarks(in: child.id) { commands?.openInNewTab(mark.url) } }
                                    Divider()
                                    MenuButton("Edit Bookmarks…", MenuSymbol.rename) { commands?.openPage(.bookmarks) }
                                }
                                .bookmarkDropInto(state: state, folderID: child.id, radius: homeTileRadius, color: colors.accent)
                                .bookmarkReorder(.folder(child.id), in: reorder, radius: homeTileRadius, color: colors.accent)
                            }
                            ForEach(marks) { mark in
                                HomeTile(title: mark.title.isEmpty ? AddressResolver.hostname(mark.url) : mark.title, colors: colors) {
                                    FaviconView(pageURL: mark.url, iconURL: mark.favicon, size: 28)
                                } open: { open(mark.url) }
                                .contextMenu {
                                    pageMenu(mark.url)
                                    Divider()
                                    MenuButton("Edit Bookmarks…", MenuSymbol.rename) { commands?.openPage(.bookmarks) }
                                }
                                .bookmarkReorder(.bookmark(mark.id), in: reorder, radius: homeTileRadius, color: colors.accent)
                            }
                        }
                    }
                }
                .id(folderID ?? "")
                .transition(folderTransition)
            }
            // A tab or a bookmark from the Bookmarks Bar dropped on the grid goes last here.
            .bookmarkDrop(state: state, chrome: nil, folderID: folderID)
        }
        .bookmarkReorderSpace(reorder, state: state, folderID: folderID,
                              items: folders.map { .folder($0.id) } + marks.map { .bookmark($0.id) },
                              parent: folder.map { $0.parentID })
    }

    /// Opens a folder (`deeper`) or goes back up, sliding the tiles the way the person moves.
    private func show(_ folder: String?, deeper: Bool) {
        folderDeeper = deeper
        withAnimation(.ikago) { folderID = folder }
    }

    private var folderTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let shift: CGFloat = folderDeeper ? 36 : -36
        return .asymmetric(insertion: .offset(x: shift).combined(with: .opacity),
                           removal: .offset(x: -shift).combined(with: .opacity))
    }

    // MARK: Section order

    private var sectionOrder: [HomeSectionKind] {
        state.browserPreferences.homeFrequentFirst == true ? [.frequent, .favorites] : [.favorites, .frequent]
    }

    /// Puts `kind` first or last (a header dragged onto the other section, or its menu).
    private func sectionMove(_ kind: HomeSectionKind, first: Bool) {
        let frequentFirst = (kind == .frequent) == first
        guard (state.browserPreferences.homeFrequentFirst == true) != frequentFirst else { return }
        withAnimation(.ikago) { state.browserPreferences.homeFrequentFirst = frequentFirst ? true : nil }
    }

    /// A picture behind Ikago Home (the photo of the day, a built-in background or the person's image), not a colour.
    private var pictured: Bool {
        let prefs = state.browserPreferences
        if photoOn { return HomePhoto.shared.image != nil }
        return prefs.homeBackgroundPreset != nil || (prefs.homeBackgroundImage == true && prefs.homeBackgroundColor == nil)
    }

    /// The person's own colour behind Ikago Home, when it's what shows (a picture or the photo of the day wins over it).
    private var backgroundColor: UInt32? {
        let prefs = state.browserPreferences
        guard !photoOn, prefs.homeBackgroundPreset == nil, prefs.homeBackgroundImage != true else { return nil }
        return prefs.homeBackgroundColor
    }

    /// Anything other than the page colour behind Ikago Home.
    private var customBackground: Bool {
        let prefs = state.browserPreferences
        return prefs.homeBackgroundImage == true || prefs.homeBackgroundColor != nil || prefs.homeBackgroundPreset != nil || photoOn
    }

    /// What lies behind Ikago Home, as the backdrop picks it: the photo, then a preset, the person's image, a colour.
    private enum BackgroundChoice: Equatable { case photo, preset(HomeBackground.Preset), image, color, plain }

    private var background: BackgroundChoice {
        let prefs = state.browserPreferences
        if photoOn { return .photo }
        if let preset = prefs.homeBackgroundPreset.flatMap(HomeBackground.Preset.init(rawValue:)) { return .preset(preset) }
        if prefs.homeBackgroundImage == true { return .image }
        return prefs.homeBackgroundColor != nil ? .color : .plain
    }

    /// A menu row checked while `choice` is the background; choosing it again (Color…, Image…) runs `choose` too.
    private func chosen(_ choice: BackgroundChoice, _ choose: @escaping () -> Void) -> Binding<Bool> {
        Binding(get: { background == choice }, set: { _ in choose() })
    }

    /// Clears every background, so the one chosen next is the only one. The person's image file stays for Image….
    private func clearBackground(keepingImage: Bool = false) {
        if photoOn { HomePhoto.shared.setEnabled(false, in: state) }
        state.browserPreferences.homeBackgroundPreset = nil
        state.browserPreferences.homeBackgroundColor = nil
        if !keepingImage { state.browserPreferences.homeBackgroundImage = nil }
    }

    /// Customize, quietly in the page's corner: the background, the sections, and what new tabs open.
    private func customize(_ colors: Palette) -> some View {
        Menu {
            // One background at a time, so one checkmark.
            Section("Background") {
                ForEach(HomeBackground.Preset.allCases) { preset in
                    Toggle(preset.name, isOn: chosen(.preset(preset)) {
                        clearBackground()
                        state.browserPreferences.homeBackgroundPreset = preset.rawValue
                    })
                }
                Toggle("Photo of the Day", isOn: chosen(.photo) {
                    clearBackground()
                    HomePhoto.shared.setEnabled(true, in: state)
                })
                Toggle("Color…", isOn: chosen(.color) {
                    SystemColorPanel.shared.show(current: state.browserPreferences.homeBackgroundColor.map { Color(hex: $0) }
                                               ?? colors.pageBackground) { color in
                        clearBackground()
                        state.browserPreferences.homeBackgroundColor = color.hexValue
                    }
                })
                Toggle("Image…", isOn: chosen(.image) {
                    if HomeBackground.choose() {
                        clearBackground(keepingImage: true)
                        state.browserPreferences.homeBackgroundImage = true
                        imageVersion += 1
                    }
                })
                Toggle("Plain", isOn: chosen(.plain) {
                    clearBackground()
                    HomeBackground.remove()
                    imageVersion += 1
                })
                Divider()
                Toggle("Blur", isOn: Binding(get: { state.browserPreferences.homeBackgroundBlur == true },
                                             set: { state.browserPreferences.homeBackgroundBlur = $0 ? true : nil }))
                    .disabled(!customBackground)
            }
            Section("Show") {
                Toggle("Favorites", isOn: Binding(get: { showsFavorites },
                                                  set: { state.browserPreferences.homeShowsFavorites = $0 ? nil : false }))
                Toggle("Frequently Visited", isOn: Binding(get: { showsFrequent },
                                                           set: { state.browserPreferences.homeShowsFrequent = $0 ? nil : false }))
                Toggle("Greeting", isOn: Binding(get: { showsGreeting }, set: { state.browserPreferences.homeGreeting = $0 ? true : nil }))
                if showsGreeting {
                    // Toggles, so choosing Change Name… again opens the editor again; one checkmark.
                    Menu("Greeting Name") {
                        Toggle(HomeGreeting.firstName.isEmpty ? "Mac Name" : "Mac Name (\(HomeGreeting.firstName))",
                               isOn: greetingName(.mac))
                        Toggle(customGreetingName.isEmpty ? "Custom Name…" : "Change Name… (\(customGreetingName))",
                               isOn: greetingName(.custom))
                        Toggle("No Name", isOn: greetingName(.none))
                    }
                    Picker("Greeting Position", selection: Binding(get: { greetingBelow },
                                                                   set: { state.browserPreferences.homeGreetingBelow = $0 ? true : nil })) {
                        Text("Above Search").tag(false)
                        Text("Below Search").tag(true)
                    }
                }
                Toggle("Quote of the Day", isOn: Binding(get: { showsQuote }, set: { state.browserPreferences.homeQuote = $0 ? true : nil }))
            }
            Picker("New Tabs Open", selection: Binding(get: { state.newTabMode }, set: { state.newTabMode = $0 })) {
                ForEach(NewTabMode.allCases) { Text($0.name).tag($0) }
            }
        } label: {
            HomeCornerButtonLabel(colors: colors)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Customize Ikago Home")
        .accessibilityLabel("Customize Ikago Home")
    }

    // MARK: Opening

    /// This tab, or with ⌘ a new one in the background, as links do.
    private func open(_ url: String) {
        docked?.onDismiss()
        if NSEvent.modifierFlags.contains(.command) { commands?.openInNewTab(url) } else { commands?.open(url, inNewTab: false) }
    }

    @ViewBuilder private func pageMenu(_ url: String) -> some View {
        MenuButton("Open in New Tab", MenuSymbol.openInTab) { commands?.openInNewTab(url) }
        MenuButton("Copy Link", MenuSymbol.copyLink) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url, forType: .string)
        }
    }
}

/// Home's two sections, in the order the person put them.
enum HomeSectionKind: String { case favorites, frequent }

/// A heading over a group of tiles. Inside a folder the heading, chevron and name together, goes back up (and takes a
/// dropped bookmark up a level). The heading drags onto the other section to swap their order; its menu does too.
private struct HomeSection<Content: View>: View {
    let kind: HomeSectionKind
    let title: String
    let colors: Palette
    let order: (HomeSectionKind, Bool) -> Void
    /// Shown above the other section.
    var first: Bool { (kind == .frequent) == frequentFirst }
    var frequentFirst = false
    var back: (() -> Void)? = nil
    /// Where a bookmark dropped on the back heading goes: the state, and the parent folder (nil: the top level).
    var backDrop: (BrowserState, String?)? = nil
    /// Moves the section's tiles; a tile let go over the back heading goes up a level.
    var reorder: BookmarkReorder? = nil
    @ViewBuilder let content: Content
    @State private var hovering = false

    private static var dragPrefix: String { "ikago-home-section:" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading
                .draggable(Self.dragPrefix + kind.rawValue)
                .contextMenu {
                    if first { MenuButton("Move Down", MenuSymbol.moveDown) { order(kind, false) } }
                    else { MenuButton("Move Up", MenuSymbol.moveUp) { order(kind, true) } }
                }
                .accessibilityAddTraits(.isHeader)
            content
        }
        // The other section's heading dropped here puts that section first.
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first, raw.hasPrefix(Self.dragPrefix),
                  let dragged = HomeSectionKind(rawValue: String(raw.dropFirst(Self.dragPrefix.count))), dragged != kind else { return false }
            order(dragged, true)
            return true
        }
    }

    @ViewBuilder private var heading: some View {
        let label = HStack(spacing: 4) {
            if back != nil {
                Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold)).frame(width: 14)
            }
            Text(title).font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(back != nil && hovering ? colors.text : colors.secondary)
        if let back {
            Button(action: back) {
                label.padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(hovering ? colors.text.opacity(0.08) : .clear))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.leading, -8)
            .onHover { hovering = $0 }
            .animation(.ikagoQuick, value: hovering)
            .help("Back")
            .modifier(BackDrop(target: backDrop, reorder: reorder, color: colors.accent))
        } else {
            label
        }
    }
}

/// A tile dragged onto the back heading, or a bookmark dropped there, moves up a level.
private struct BackDrop: ViewModifier {
    let target: (BrowserState, String?)?
    let reorder: BookmarkReorder?
    let color: Color
    func body(content: Content) -> some View {
        if let target, let reorder {
            content.bookmarkDropInto(state: target.0, folderID: target.1, radius: 12, color: color)
                .bookmarkReorderUp(reorder, color: color)
        } else {
            content
        }
    }
}

/// Tiles in rows that fill the width: as many columns as fit at the narrowest, each as wide as the room allows up to the
/// widest, tiles centred in them and rows as tall as their tallest name. Every tile is laid out (not lazily), so a drag
/// knows every tile's place.
private struct TileGrid: Layout {
    private let minimum: CGFloat = 88, maximum: CGFloat = 104, spacing: CGFloat = 14, rowSpacing: CGFloat = 18

    private func columns(_ width: CGFloat) -> (count: Int, width: CGFloat) {
        let width = width.isFinite ? max(width, minimum) : minimum * 6 + spacing * 5
        let count = max(1, Int((width + spacing) / (minimum + spacing)))
        return (count, min(maximum, (width - spacing * CGFloat(count - 1)) / CGFloat(count)))
    }

    /// Each row's top, and the height of the whole grid.
    private func rows(_ subviews: Subviews, columns: (count: Int, width: CGFloat)) -> (tops: [CGFloat], height: CGFloat) {
        var tops: [CGFloat] = [], y: CGFloat = 0
        for start in stride(from: 0, to: subviews.count, by: columns.count) {
            let row = subviews[start..<min(start + columns.count, subviews.count)]
            let height = row.map { $0.sizeThatFits(ProposedViewSize(width: columns.width, height: nil)).height }.max() ?? 0
            tops.append(y)
            y += height + rowSpacing
        }
        return (tops, max(0, y - rowSpacing))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? minimum * 6 + spacing * 5
        return CGSize(width: width.isFinite ? width : minimum * 6 + spacing * 5, height: rows(subviews, columns: columns(width)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = columns(bounds.width), tops = rows(subviews, columns: columns).tops
        for (index, subview) in subviews.enumerated() {
            let column = CGFloat(index % columns.count)
            subview.place(at: CGPoint(x: bounds.minX + column * (columns.width + spacing) + columns.width / 2,
                                      y: bounds.minY + tops[index / columns.count]),
                          anchor: .top, proposal: ProposedViewSize(width: columns.width, height: nil))
        }
    }
}

/// A tile's corners, and those of the light that shows where a dragged tile goes.
private let homeTileRadius = Radius.card + 2

/// An icon on a rounded tile with its name under it; the tile lifts a little under the pointer.
private struct HomeTile<Icon: View>: View {
    let title: String
    let colors: Palette
    @ViewBuilder let icon: Icon
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(spacing: 8) {
                icon
                    .frame(width: 64, height: 64)
                    .homeFrosted(RoundedRectangle(cornerRadius: homeTileRadius, style: .continuous), colors: colors,
                                 tint: hovering ? 0.09 : 0.05)
                    .scaleEffect(hovering ? 1.04 : 1)
                // A long name fades out at the end of its second line.
                TwoLineFadingText(text: title, size: 11.5).foregroundStyle(colors.text)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 92)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// A folder's tile: the icons of its first four bookmarks in a 2×2 grid, or a folder symbol when it has none.
private struct FolderPreview: View {
    let icons: [(url: String, favicon: String?)]
    let colors: Palette

    var body: some View {
        if icons.isEmpty {
            Image(systemName: "folder").font(.system(size: 24, weight: .regular)).foregroundStyle(colors.secondary)
        } else {
            let columns = [GridItem(.fixed(20), spacing: 6), GridItem(.fixed(20), spacing: 6)]
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(icons.enumerated()), id: \.offset) { _, item in
                    FaviconView(pageURL: item.url, iconURL: item.favicon, size: 18).frame(width: 20, height: 20)
                }
            }
            .frame(width: 46)
        }
    }
}

/// Customize's button in Home's corner: a quiet round icon, filled on hover.
private struct HomeCornerButtonLabel: View {
    let colors: Palette
    @State private var hovering = false

    var body: some View {
        Image(systemName: "slider.horizontal.3").font(.system(size: 13, weight: .medium))
            .foregroundStyle(hovering ? colors.text : colors.secondary)
            .frame(width: 32, height: 32)
            .homeFrosted(Circle(), colors: colors, tint: hovering ? 0.1 : 0.05)
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .animation(.ikagoQuick, value: hovering)
    }
}

extension EnvironmentValues {
    /// A picture lies behind Ikago Home: the scheme its frost takes (dark over the photo of the day, whose ink is light),
    /// or nil over a plain colour.
    @Entry var homeFrost: ColorScheme? = nil
    /// The sections sit on Home's panel over a picture: their tiles are drawn flat, as on a plain colour (the panel is
    /// the ground).
    @Entry var homeOnPanel = false
}

extension View {
    /// Home's surfaces (the search field, the tiles, the corner button): a quiet tint over a colour; over a picture, a
    /// blurred material under the tint, so the photo behind never washes out an icon or a word.
    fileprivate func homeFrosted<S: Shape>(_ shape: S, colors: Palette, tint: Double) -> some View {
        modifier(HomeFrosted(shape: shape, colors: colors, tint: tint))
    }

    /// Home's sections over a picture: one lightly blurred panel, like a widget, so every header, name and tile reads on
    /// calm ground instead of the photo, with no shadows or glows. Inside it they are drawn flat. Over a colour nothing
    /// changes.
    fileprivate func homePanel(_ colors: Palette) -> some View { modifier(HomePanel(colors: colors)) }
}

private struct HomePanel: ViewModifier {
    let colors: Palette
    @Environment(\.homeFrost) private var frost

    func body(content: Content) -> some View {
        if let frost {
            let shape = RoundedRectangle(cornerRadius: Radius.bar, style: .continuous)
            let dark = frost == .dark
            content
                .environment(\.homeOnPanel, true)
                .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 24)
                .background {
                    // A little blur, so the photo stays itself behind the tiles while every name reads on calm ground.
                    shape.fill(.ultraThinMaterial).environment(\.colorScheme, frost)
                        .overlay(shape.fill(dark ? Color.black.opacity(0.16) : Color.white.opacity(0.2)))
                        .overlay(shape.strokeBorder((dark ? Color.white : Color.black).opacity(dark ? 0.08 : 0.05), lineWidth: 0.5))
                }
        } else {
            content
        }
    }
}

/// Home's surfaces. On the panel they are flat tints: the panel is their ground, and glass or frost on it only adds
/// edges and glows. Elsewhere, with Liquid Glass on, they are glass; over a picture, a blurred material under the tint,
/// so an icon reads on frost rather than on the photo; over a plain colour, a tint.
private struct HomeFrosted<S: Shape>: ViewModifier {
    let shape: S
    let colors: Palette
    let tint: Double
    @Environment(\.homeFrost) private var frost
    @Environment(\.homeOnPanel) private var onPanel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if colors.glass && !reduceTransparency && !onPanel {
            content.glassEffect(.regular.tint(colors.text.opacity(tint)), in: shape)
        } else {
            content.background {
                if let frost, !onPanel, !reduceTransparency {
                    shape.fill(.regularMaterial)
                        .overlay(shape.fill(colors.text.opacity(tint)))
                        .environment(\.colorScheme, frost)
                } else {
                    shape.fill(colors.text.opacity(tint * 1.6))
                }
            }
        }
    }
}
