import AppKit
import SwiftUI

/// Choose your engine: WebKit or Chromium, as two cards.
struct EngineSettingsSection: View {
    @Bindable var state: BrowserState

    private var chosen: BrowserEngine { state.browserPreferences.preferredEngine }

    var body: some View {
        PageSection(title: "Browser Engine",
                    footer: "Tabs, history and bookmarks stay the same, and most sign-ins carry over.") {
            VStack(spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 10) { cards }
                    VStack(spacing: 10) { cards }
                }
                if chosen != BrowserRuntime.engine {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.secondary)
                        Text("Relaunch to switch to \(chosen.title).").font(.system(size: 13))
                        Spacer(minLength: 8)
                        Button("Relaunch Now") { state.saveNow(); AppRelaunch.relaunch() }.buttonStyle(SettingsButtonStyle(prominent: true))
                    }
                    .padding(.horizontal, 4)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(.vertical, 14)
            .animation(.ikagoQuick, value: chosen)
        }
        // General ▸ Advanced: shown whichever engine is chosen, since sites can use Chromium by their own rule.
        do {
            PageSection(title: "Advanced", footer: "Applies to pages that open in Chromium.") {
                PageRow(title: "Translate X videos", subtitle: "Converts X’s H.264 video to AV1 on this Mac so it plays") {
                    Toggle("", isOn: Binding(get: { state.browserPreferences.chromiumVideoTranslation ?? true }, set: { on in
                        state.browserPreferences.chromiumVideoTranslation = on
                        state.saveNow()
                        MediaTranslation.apply(on)
                    })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                PageRow(title: "Suggest WebKit for video that won’t play",
                        subtitle: "A card offers to open the site in WebKit when Chromium can’t play its video or music. Nothing changes unless you choose it.") {
                    HStack(spacing: 8) {
                        if let off = state.browserPreferences.siteSuggestionsOff, !off.isEmpty {
                            Button("Ask Again for \(off.count) \(off.count == 1 ? "Site" : "Sites")") { state.resetEngineSuggestions() }
                                .controlSize(.small)
                        }
                        Toggle("", isOn: Binding(get: { state.browserPreferences.suggestsWebKit ?? true }, set: { state.browserPreferences.suggestsWebKit = $0 }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                }
                ChromiumRemovalRow(state: state)
            }
        }
    }

    @ViewBuilder private var cards: some View {
        ForEach(BrowserEngine.allCases) { engine in
            EngineCard(engine: engine, selected: chosen == engine, running: BrowserRuntime.engine == engine) {
                state.browserPreferences.preferredEngine = engine
                state.saveNow()
            }
        }
    }
}

private struct EngineCard: View {
    let engine: BrowserEngine
    let selected: Bool
    let running: Bool
    let action: () -> Void

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.control, style: .continuous) }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    EngineLogo(engine: engine, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(engine.title).font(.system(size: 13, weight: .semibold))
                        Text(running ? "Running" : selected ? "After relaunch" : engine.tagline)
                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15)).foregroundStyle(selected ? Color.settingsAccent : Color.secondary.opacity(0.5))
                }
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(engine.traits, id: \.title) { trait in
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Image(systemName: trait.good ? "checkmark" : "minus")
                                .font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).frame(width: 10)
                            Text(trait.title).font(.system(size: 11)).foregroundStyle(trait.good ? .primary : .secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(shape.fill(Color.primary.opacity(0.03)))
            .overlay(shape.strokeBorder(selected ? Color.settingsAccent : Color(nsColor: .separatorColor), lineWidth: selected ? 1.5 : 0.5))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel("\(engine.title) engine")
    }
}

extension BrowserEngine {
    var tagline: String { self == .webkit ? "Built into macOS" : "Open source" }
}

private extension BrowserEngine {
    var traits: [(title: String, good: Bool)] {
        switch self {
        case .webkit:
            [("Apple Passwords", true), ("Protected video such as Netflix", true), ("Updates with macOS", true)]
        case .chromium:
            [("Widest site compatibility", true), ("Docked DevTools", true), ("Automatic security updates", true)]
        }
    }
}

/// General ▸ Advanced ▸ Remove Chromium (`ChromiumRemoval`): shown while Chromium has data on this Mac, or its removal
/// waits for a launch without it.
private struct ChromiumRemovalRow: View {
    let state: BrowserState
    @State private var size: Int64?
    @State private var removed = false
    @State private var pending = ChromiumRemoval.isPending

    var body: some View {
        Group {
            if pending {
                PageDivider()
                PageRow(title: "Chromium will be removed", subtitle: "Its data goes the next time Ikago opens. WebKit is your engine.") {
                    Button("Quit Ikago") { NSApp.terminate(nil) }
                }
            } else if removed {
                PageDivider()
                PageRow(title: "Chromium removed", subtitle: "WebKit is your engine. Choose Chromium above to use it again.") {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.settingsAccent)
                }
            } else if ChromiumRemoval.hasData(in: ChromiumRemoval.root) {
                PageDivider()
                PageRow(title: "Remove Chromium",
                        subtitle: "Its website data, extensions and cache\(size.map { " (" + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) + ")" } ?? ""). WebKit becomes your engine, and Chromium won’t start unless you choose it again.") {
                    Button("Remove…") { confirm() }
                }
            }
        }
        .task { size = await ChromiumRemoval.size(in: ChromiumRemoval.root) }
    }

    private func confirm() {
        let alert = NSAlert()
        alert.messageText = "Remove Chromium?"
        alert.informativeText = "WebKit becomes your engine, also for sites you set to Chromium. Chromium’s website data, extensions and cache are removed, so you’ll be signed out of sites you only used there. Your tabs, history, bookmarks and passwords stay."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        withAnimation(.ikago) {
            if ChromiumRemoval.remove(state: state) { removed = true } else { pending = true }
        }
    }
}

