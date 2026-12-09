import SwiftUI

// MARK: - Tab row
/// A site's favicon, the site's /favicon.ico before the page reports one, or the symbol of
/// a Ikago page.
struct FaviconView: View {
    private let url: URL?
    private let pageURL: String
    private let symbol: String?
    /// `url` is only the site's /favicon.ico, guessed: an icon the site reported before (often far sharper) wins.
    private let guessed: Bool
    @State private var cachedImage: NSImage?
    @State private var displayedSite: String
    @Environment(\.privateBrowsing) private var privateBrowsing
    /// Icons follow the mode they're drawn in: a site's dark icon, and SVG icons' own dark styles.
    @Environment(\.colorScheme) private var colorScheme
    var size: CGFloat = 16
    /// A live tab's id: an agent driving it shows its mark on the icon (`AgentBadge`), wherever the icon is drawn.
    private var tabID: String?

    init(tab: TabItem, size: CGFloat = 16) {
        tabID = tab.id
        symbol = InternalPage(url: tab.url)?.symbol
        url = tab.faviconURL ?? Self.fallback(for: tab.url)
        guessed = tab.faviconURL == nil
        pageURL = tab.url
        // An extension's page (Momentum's new tab) shows its extension's icon.
        _cachedImage = State(initialValue: ExtensionPageIcon.image(for: tab.url)
            ?? FaviconCache.shared.cachedImage(pageURL: tab.url, iconURL: url))
        _displayedSite = State(initialValue: FaviconCache.siteKey(tab.url))
        self.size = size
    }

    /// For a page URL without a live tab (history rows).
    init(pageURL: String, iconURL: String? = nil, size: CGFloat = 16) {
        self.pageURL = pageURL
        symbol = InternalPage(url: pageURL)?.symbol
        let given = iconURL.flatMap(URL.init(string:))
        url = given ?? Self.fallback(for: pageURL)
        guessed = given == nil
        _cachedImage = State(initialValue: given == nil
            ? FaviconCache.shared.cachedImage(pageURL: pageURL, iconURL: nil) ?? FaviconCache.shared.cachedImage(pageURL: pageURL, iconURL: url)
            : FaviconCache.shared.cachedImage(pageURL: pageURL, iconURL: url))
        _displayedSite = State(initialValue: FaviconCache.siteKey(pageURL))
        self.size = size
    }

    private static func fallback(for page: String) -> URL? {
        guard var parts = URLComponents(string: page), ["https", "http"].contains(parts.scheme ?? ""), parts.host != nil else { return nil }
        parts.path = "/favicon.ico"; parts.query = nil; parts.fragment = nil
        return parts.url
    }

    var body: some View {
        Group {
            if let symbol {
                Image(systemName: symbol).resizable().scaledToFit().fontWeight(.medium).foregroundStyle(.secondary)
            } else {
                if let cachedImage {
                    // Only bitmaps are rounded: clipping a symbol this way made some (clock, arrow.down.circle) vanish.
                    Image(nsImage: cachedImage).resizable().interpolation(.high)
                        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
                } else {
                    Image(systemName: "globe").resizable().scaledToFit().foregroundStyle(.secondary)
                }
            }
        }
        .task(id: pageURL + "|" + (url?.absoluteString ?? "") + "|\(colorScheme == .dark)|\(FaviconCache.shared.revision)") {
            let dark = colorScheme == .dark
            let site = FaviconCache.siteKey(pageURL)
            if let own = ExtensionPageIcon.image(for: pageURL) { cachedImage = own; displayedSite = site; return }
            // What the page reported for this mode (both modes are kept), so a sleeping tab needn't wake to switch.
            let remembered = FaviconCache.shared.modeImage(pageURL: pageURL, dark: dark)
                ?? (guessed ? FaviconCache.shared.cachedImage(pageURL: pageURL, iconURL: nil, dark: dark) : nil)
            let saved = remembered ?? FaviconCache.shared.cachedImage(pageURL: pageURL, iconURL: url, dark: dark)
            if site != displayedSite { cachedImage = saved; displayedSite = site }
            else if let saved { cachedImage = saved }
            // The icon the site itself reported is kept: fetching the guessed /favicon.ico would replace it with a
            // 16 px one, which looked blurry on Ikago Home's large tiles.
            if remembered != nil { return }
            if let url, let image = await FaviconCache.shared.image(pageURL: pageURL, iconURL: url, persist: !privateBrowsing, dark: dark), !Task.isCancelled {
                cachedImage = image
            }
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if let tabID, let agent = AgentActivity.shared.tabs[tabID] {
                let badge = max(10, size * 0.68)
                AgentBadge(agent: agent.agent, working: agent.working, size: badge).offset(x: badge * 0.35, y: badge * 0.3)
            }
        }
    }
}

/// One tab in the sidebar. The active tab's background fades between rows (`TabSelectionHighlight`); the close button
/// appears on hover.
struct TabRowView: View {
    let tab: TabItem
    let isActive: Bool
    let isInSplit: Bool
    let colors: Palette
    weak var commands: BrowserCommands?
    var namedRail = false
    /// A chat's last use (`ChatRow`): shown at the row's end at rest, where the close button comes on hover.
    var time: Date? = nil
    /// A sleeping tab is dimmed with a moon; a chat (`ChatRow`) looks the same asleep or awake, like an app's list.
    var marksSleep = true
    /// A row of a list that packs its rows close (the Chats section): a little shorter.
    var height: CGFloat = 34

    var body: some View {
        let _ = RenderProbe.hit("TabRowView")
        TabRowHoverContainer(tab: tab, isActive: isActive, isInSplit: isInSplit, colors: colors,
                             commands: commands, namedRail: namedRail, time: time, marksSleep: marksSleep, height: height,
                             lead: TabRowLead(tab: tab, isActive: isActive, colors: colors, namedRail: namedRail))
    }
}

/// The row's favicon and title: isolated from hover state so sweeping the pointer across rows never re-evaluates
/// `FaviconView` or `fadeTruncated`.
private struct TabRowLead: View {
    let tab: TabItem
    let isActive: Bool
    let colors: Palette
    let namedRail: Bool

    var body: some View {
        HStack(spacing: 9) {
            ZStack {
                FaviconView(tab: tab)
                    .opacity(tab.isLoading ? 0.35 : 1)
                if tab.isLoading { ProgressView().controlSize(.mini).scaleEffect(0.7) }
            }
            .frame(width: namedRail ? 36 : 16, height: 16)
            .padding(.trailing, namedRail ? -9 : 0)

            Text(tab.displayTitle)
                .foregroundStyle(isActive ? colors.text : colors.text.opacity(0.85))
                .fadeTruncated()
        }
    }
}

private struct TabRowHoverContainer<Lead: View>: View {
    let tab: TabItem
    let isActive: Bool
    let isInSplit: Bool
    let colors: Palette
    weak var commands: BrowserCommands?
    let namedRail: Bool
    let time: Date?
    let marksSleep: Bool
    let height: CGFloat
    let lead: Lead
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let _ = RenderProbe.hit("TabRowHover")
        let news = tab.attention.visible(whileActive: isActive)
        HStack(spacing: 9) {
            lead
            Spacer(minLength: 4)
            if tab.showsSleeping && marksSleep { SleepingTabIcon(colors: colors) }
            TabMediaIndicators(tab: tab, colors: colors, commands: commands)
            if news != .none {
                AttentionBadge(attention: news).recordLayout("attention-list-\(tab.id)")
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
            }
            if let time, !hovering, news == .none {
                Text(ChatTime.label(time)).font(.system(size: 11).monospacedDigit()).foregroundStyle(colors.tertiary)
                    .lineLimit(1).fixedSize().transition(.opacity)
            }
            if hovering {
                Button { withAnimation(.ikago) { commands?.closeTab(tab.id) } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(colors.hover.opacity(1.5)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(colors.secondary)
                .help("Close Tab (⌘W)")
                .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
        }
        .animation(reduceMotion ? nil : .ikagoQuick, value: news)
        .font(.system(size: 13, weight: isActive ? .medium : .regular))
        .padding(.leading, namedRail ? 0 : 10)
        .padding(.trailing, 10)
        .frame(height: namedRail ? 36 : height)
        .background {
            if isInSplit {
                if isActive {
                    RoundedRectangle(cornerRadius: Radius.row - 2, style: .continuous).fill(colors.hover.opacity(1.6)).padding(2)
                } else if hovering {
                    RoundedRectangle(cornerRadius: Radius.row - 2, style: .continuous).fill(colors.hover).padding(2)
                }
            } else {
                TabSelectionHighlight(shape: RoundedRectangle(cornerRadius: Radius.row, style: .continuous), active: isActive,
                                      colors: colors)
                if !isActive && hovering {
                    RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(colors.hover)
                }
            }
        }
        .contentShape(Rectangle())
        .tabPeek(tab, commands: commands)
        .sidebarHover($hovering)
        .animation(.ikagoQuick, value: hovering)
        .opacity(tab.showsSleeping && marksSleep ? 0.48 : 1)
    }
}

struct SleepingTabIcon: View {
    let colors: Palette

    var body: some View {
        Image(systemName: "moon.zzz")
            .font(.system(size: 10))
            .foregroundStyle(colors.secondary)
            .accessibilityLabel("Sleeping tab")
    }
}

/// Camera / microphone in use (each a menu to mute, stop or pick the mic), and a speaker that mutes or unmutes the tab.
struct TabMediaIndicators: View {
    let tab: TabItem
    let colors: Palette
    weak var commands: BrowserCommands?

    var body: some View {
        HStack(spacing: 6) {
            if tab.cameraActive { CaptureMenu(tab: tab, microphone: false, commands: commands) }
            if tab.microphoneActive { CaptureMenu(tab: tab, microphone: true, commands: commands) }
            TabAudioButton(tab: tab, colors: colors, commands: commands)
        }
        .animation(.ikagoQuick, value: tab.isPlayingAudio)
    }
}

// MARK: - Tab audio button
struct TabAudioButton: View {
    let tab: TabItem
    let colors: Palette
    weak var commands: BrowserCommands?

    var body: some View {
        if tab.isMuted || tab.isPlayingAudio {
            Button { commands?.toggleMute(tab.id) } label: {
                Image(systemName: tab.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(colors.secondary)
            .help(tab.isMuted ? "Unmute Tab" : "Mute Tab")
            .accessibilityLabel("\(tab.isMuted ? "Unmute" : "Mute") \(tab.displayTitle)")
        }
    }
}
