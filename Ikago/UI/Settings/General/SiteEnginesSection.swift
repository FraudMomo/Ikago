import SwiftUI

/// Which engine opens which site: ready-made lists that open to show their sites, a search across all of them and the
/// person's own sites, then the person's own sites. Shown under the engine cards.
struct SiteEnginesSection: View {
    @Bindable var state: BrowserState
    init(state: BrowserState) {
        self.state = state
#if DEBUG
        _open = State(initialValue: Self.previewOpen)
        _query = State(initialValue: Self.previewQuery)
#endif
    }
#if DEBUG
    /// The driver's pictures: lists shown open and a search typed in (`siteenginespreview`).
    nonisolated(unsafe) static var previewOpen: Set<String> = []
    nonisolated(unsafe) static var previewQuery = ""
#endif
    @State private var newSite = ""
    @State private var newEngine = BrowserEngine.webkit
    @State private var invalid = false
    @State private var query = ""
    @State private var open: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var preferences: BrowserPreferences { state.browserPreferences }
    private var defaultEngine: BrowserEngine { preferences.preferredEngine }
    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    private var motion: Animation? { reduceMotion ? nil : .ikagoQuick }

    var body: some View {
        PageSection(title: "Engine by Site", footer: "Your own sites win over these lists. Private windows use \(defaultEngine.title).") {
            SiteSearchField(text: $query).padding(.vertical, 12)
            PageDivider()
            if searching {
                results
            } else {
                ForEach(Array(SiteEngineList.all.enumerated()), id: \.element.id) { index, list in
                    if index > 0 { PageDivider() }
                    listRow(list)
                }
            }
        }
        PageSection(title: "Your Sites", footer: "Includes subdomains.") {
            let rules = (preferences.siteEngines ?? [:]).sorted { $0.key < $1.key }
            ForEach(Array(rules.enumerated()), id: \.element.key) { index, rule in
                if index > 0 { PageDivider() }
                PageRow(title: rule.key, figure: AnyView(SiteGlyph(site: rule.key))) {
                    HStack(spacing: 6) {
                        enginePicker(siteSelection(rule.key), allowsDefault: false)
                        SiteIconButton(symbol: "minus", help: "Remove \(rule.key)") { state.setSiteEngine(nil, for: rule.key) }
                            .foregroundStyle(.secondary).help("Remove \(rule.key)")
                    }
                }
            }
            if !rules.isEmpty { PageDivider() }
            PageRow(title: "Add a site", subtitle: invalid ? "Enter a site such as example.com." : nil) {
                HStack(spacing: 6) {
                    TextField("example.com", text: $newSite).textFieldStyle(.roundedBorder).frame(width: 150).onSubmit(add)
                    EngineLogo(engine: newEngine, size: 16)
                    SettingsMenu(selection: $newEngine, options: BrowserEngine.allCases.map { ($0, $0.title) })
                    Button("Add", action: add).disabled(newSite.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        if state.siteEnginesNeedRelaunch {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.secondary)
                Text("Relaunch to start Chromium for these sites and Spaces.").font(.system(size: 13))
                Spacer(minLength: 8)
                Button("Relaunch Now") { state.saveNow(); AppRelaunch.relaunch() }.buttonStyle(SettingsButtonStyle(prominent: true))
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: Lists

    /// One list: its symbol, name, site count and engine; the chevron opens it to show every site.
    private func listRow(_ list: SiteEngineList) -> some View {
        let isOpen = open.contains(list.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button { withAnimation(motion) { if isOpen { open.remove(list.id) } else { open.insert(list.id) } } } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 12)
                        SettingTile(symbol: list.symbol, tint: Self.tint(list.id))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(list.title).font(.system(size: 13, weight: .medium))
                            Text("\(list.sites.count) sites").font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(list.title), \(list.sites.count) sites")
                .accessibilityHint(isOpen ? "Hides the sites" : "Shows the sites")
                enginePicker(listSelection(list.id)).controlSize(.small)
            }
            .padding(.vertical, 12).frame(minHeight: 56)
            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        EngineLogo(engine: list.suggested, size: 13)
                        Text("\(list.suggested.title) suggested. \(list.reason)").font(.system(size: 12)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(list.sites, id: \.self) { site in SiteChip(site: site, engine: ownEngine(site, in: list)) }
                    }
                }
                .padding(.leading, 22).padding(.bottom, 14)
                .transition(.opacity.combined(with: .offset(y: -4)))
            }
        }
    }

    /// The engine a site opens in when it differs from its list's choice (another rule is more specific), else nil.
    private func ownEngine(_ site: String, in list: SiteEngineList) -> BrowserEngine? {
        let effective = SiteEngines.rule(forHost: site, preferences: preferences) ?? defaultEngine
        let listed = preferences.siteEngineLists?[list.id].flatMap(BrowserEngine.init(rawValue:)) ?? defaultEngine
        return effective == listed ? nil : effective
    }

    private static func tint(_ id: String) -> Color {
        switch id {
        case "social": .pink
        case "video": .red
        case "music": .indigo
        case "calls": .green
        case "google": .blue
        default: .purple
        }
    }

    // MARK: Search

    private struct Match: Identifiable {
        let site: String
        let source: String
        var id: String { site }
    }

    /// The person's sites and the lists' sites that contain the query, and the typed site itself when no list has it.
    private var matches: [Match] {
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        var found: [Match] = (preferences.siteEngines ?? [:]).keys.sorted().filter { $0.contains(text) }.map { Match(site: $0, source: "Your site") }
        for (site, list) in SiteEngineList.sites(matching: text) where !found.contains(where: { $0.site == site }) {
            found.append(Match(site: site, source: list.title))
        }
        if let typed = SiteEngines.normalizedSite(text), !found.contains(where: { $0.site == typed }) {
            found.append(Match(site: typed, source: SiteEngines.rule(forHost: typed, preferences: preferences) == nil ? "Not in a list" : "Covered by a list"))
        }
        return Array(found.prefix(60))
    }

    @ViewBuilder private var results: some View {
        let found = matches
        if found.isEmpty {
            Text("No sites match. Type a full address, such as example.com, to choose its engine.")
                .font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 16)
        }
        ForEach(Array(found.enumerated()), id: \.element.id) { index, match in
            if index > 0 { PageDivider() }
            HStack(spacing: 12) {
                SiteGlyph(site: match.site, size: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(match.site).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(match.source).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                resultPicker(match.site)
            }
            .padding(.vertical, 9).frame(minHeight: 46)
        }
    }

    /// The engine this site opens in now, with a menu to give it a rule of its own or to follow its list again.
    private func resultPicker(_ site: String) -> some View {
        let own = preferences.siteEngines?[site]
        var without = preferences
        without.siteEngines?[site] = nil
        let automatic = SiteEngines.rule(forHost: site, preferences: without) ?? defaultEngine
        let effective = own.flatMap(BrowserEngine.init(rawValue:)) ?? automatic
        return HStack(spacing: 8) {
            EngineLogo(engine: effective, size: 16)
            SettingsMenu(selection: siteSelection(site), options: [("", "Automatic (\(automatic.title))")] + BrowserEngine.allCases.map { ($0.rawValue, $0.title) })
        }
        .controlSize(.small)
    }

    // MARK: Pickers

    /// The menu, with the logo of the engine these sites actually open in beside it.
    private func enginePicker(_ selection: Binding<String>, allowsDefault: Bool = true) -> some View {
        HStack(spacing: 8) {
            EngineLogo(engine: BrowserEngine(rawValue: selection.wrappedValue) ?? defaultEngine, size: 16)
            SettingsMenu(selection: selection, options: (allowsDefault ? [("", "Default (\(defaultEngine.title))")] : [])
                         + BrowserEngine.allCases.map { ($0.rawValue, $0.title) })
        }
    }

    private func listSelection(_ id: String) -> Binding<String> {
        Binding(get: { preferences.siteEngineLists?[id] ?? "" },
                set: { state.setListEngine(BrowserEngine(rawValue: $0), for: id) })
    }

    /// A site's own rule: setting an engine adds it, "" (Automatic) removes it.
    private func siteSelection(_ site: String) -> Binding<String> {
        Binding(get: { preferences.siteEngines?[site] ?? "" },
                set: { state.setSiteEngine(BrowserEngine(rawValue: $0), for: site) })
    }

    private func add() {
        guard let site = SiteEngines.normalizedSite(newSite) else { invalid = true; return }
        invalid = false
        state.setSiteEngine(newEngine, for: site)
        newSite = ""
    }
}

// MARK: - Pieces

/// "Search sites" in the card's own quiet style.
private struct SiteSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary)
            TextField("Search sites", text: $text).textFieldStyle(.plain).font(.system(size: 13))
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 9).frame(height: 30)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5))
    }
}

/// A site in an open list: its icon and name, and the engine it opens in when another rule beats its list's. Plain on
/// purpose: an open list holds dozens, so no hover state or effect of its own.
private struct SiteChip: View {
    let site: String
    let engine: BrowserEngine?

    var body: some View {
        HStack(spacing: 7) {
            SiteGlyph(site: site)
            Text(site).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
            if let engine {
                Spacer(minLength: 0)
                EngineLogo(engine: engine, size: 12).help("Opens in \(engine.title): a more specific rule applies")
            }
        }
        .padding(.horizontal, 8).frame(height: 28).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(Color.primary.opacity(0.04)))
        .help(site)
    }
}

/// A site's icon from Ikago's favicon cache, or its first letter on a tinted tile. It never fetches: listing dozens of
/// sites the person may never visit must not contact them. The cache is asked once per site and mode, after the glyph
/// appears, never while a view is being built: a miss can mean reading and opening a file, and a scrolled list builds
/// its rows again and again.
struct SiteGlyph: View {
    let site: String
    var size: CGFloat = 16
    @State private var image: NSImage?
    @Environment(\.colorScheme) private var scheme

    private static let tints: [Color] = [.blue, .pink, .orange, .green, .purple, .teal, .red, .indigo]
    /// What the cache answered, a miss included, for this run of Settings.
    @MainActor private static var answers: [String: NSImage?] = [:]

    @MainActor private static func cached(_ site: String, dark: Bool) -> NSImage? {
        let key = (dark ? "d:" : "l:") + site
        if let answer = answers[key] { return answer }
        let image = ["https://\(site)", "https://www.\(site)"].lazy.compactMap { FaviconCache.shared.cachedImage(pageURL: $0, iconURL: nil, dark: dark) }.first
        answers[key] = image
        return image
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else {
                let tint = Self.tints[site.utf8.reduce(0) { ($0 &+ Int($1)) % Self.tints.count }]
                Text(site.first.map { String($0).uppercased() } ?? "?").font(.system(size: size * 0.58, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: size, height: size)
                    .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(tint.opacity(0.16)))
            }
        }
        .frame(width: size, height: size)
        .task(id: scheme) { image = Self.cached(site, dark: scheme == .dark) }
        .accessibilityHidden(true)
    }
}
