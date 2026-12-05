import SwiftUI

/// Settings ▸ On Startup: what a launch shows (`StartupBehavior`), every choice in sight as a radio row, and under
/// specific pages their list: each page's address to edit or remove, a new one, or the Space's open tabs.
struct StartupSettingsSection: View {
    let state: BrowserState

    var body: some View {
        let current = state.browserPreferences.onStartup ?? .continueSession
        PageSection(title: "When Ikago Opens") {
            ForEach(Array(StartupBehavior.allCases.enumerated()), id: \.element) { index, choice in
                if index > 0 { PageDivider() }
                StartupChoiceRow(choice: choice, selected: choice == current) {
                    withAnimation(.ikago) { state.browserPreferences.onStartup = choice == .continueSession ? nil : choice }
                }
                if choice == .pages && current == .pages {
                    StartupPagesList(state: state)
                        .transition(.opacity)
                }
            }
        }
    }
}

/// One choice: a radio mark, its name and a line on what it does. The whole row picks it.
private struct StartupChoiceRow: View {
    let choice: StartupBehavior
    let selected: Bool
    let pick: () -> Void
    @State private var hovering = false
    @Environment(\.settingsSurface) private var settingsSurface

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().strokeBorder(Color.primary.opacity(selected ? 0 : 0.25), lineWidth: 1.5)
                    Circle().fill(Color.accentColor).opacity(selected ? 1 : 0)
                    Circle().fill(.white).frame(width: 6, height: 6).opacity(selected ? 1 : 0)
                }
                .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice.name).font(.system(size: 13, weight: settingsSurface ? .medium : .regular))
                    Text(choice.detail).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, settingsSurface ? 0 : 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .opacity(hovering && !selected ? 0.85 : 1)
        .animation(.ikagoQuick, value: selected)
        .animation(.ikagoQuick, value: hovering)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityHint(choice.detail)
    }
}

/// The pages the specific-pages choice opens, in order.
private struct StartupPagesList: View {
    let state: BrowserState
    /// Settings' panels have no side margin of their own, the in-page sheets do (as `PageRow`).
    @Environment(\.settingsSurface) private var settingsSurface
    /// In line with the choice's name, past its radio mark.
    private var inset: CGFloat { (settingsSurface ? 0 : 16) + 28 }

    private var pages: [String] { state.browserPreferences.startupPages ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(pages.enumerated()), id: \.offset) { index, page in
                StartupPageRow(text: Binding(
                    get: { index < pages.count ? pages[index] : "" },
                    set: { text in edit { if index < $0.count { $0[index] = text } } }),
                    remove: { withAnimation(.ikagoQuick) { edit { if index < $0.count { $0.remove(at: index) } } } })
                PageDivider().padding(.leading, 28)
            }
            HStack(spacing: 8) {
                Button("Add Page") { withAnimation(.ikagoQuick) { edit { $0.append("") } } }
                    .disabled(pages.count >= StartupBehavior.pageLimit)
                Button("Use Current Tabs") { withAnimation(.ikagoQuick) { edit { $0 = openPages } } }
                    .disabled(openPages.isEmpty)
                    .help("The pages open in this Space now, not counting pinned tabs")
            }
            .buttonStyle(SettingsButtonStyle())
            .padding(.leading, inset).padding(.trailing, inset - 28)
            .padding(.top, pages.isEmpty ? 0 : 12)
            .padding(.bottom, 14)
        }
    }

    /// The Space's open web pages, pinned ones left out (they are there at every launch already).
    private var openPages: [String] {
        let urls = state.tabs.filter { $0.spaceID == state.activeSpaceID && !$0.pinned && AddressResolver.isWebURL($0.url) }.map(\.url)
        var seen = Set<String>()
        return Array(urls.filter { seen.insert($0).inserted }.prefix(StartupBehavior.pageLimit))
    }

    private func edit(_ change: (inout [String]) -> Void) {
        var list = pages
        change(&list)
        state.browserPreferences.startupPages = list.isEmpty ? nil : Array(list.prefix(StartupBehavior.pageLimit))
    }
}

/// One page to open: its address, edited in place, and a remove button that shows on hover.
private struct StartupPageRow: View {
    @Binding var text: String
    let remove: () -> Void
    @State private var hovering = false
    @Environment(\.settingsSurface) private var settingsSurface
    private var inset: CGFloat { (settingsSurface ? 0 : 16) + 28 }
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "globe").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 16)
            TextField("Address", text: $text, prompt: Text("example.com"))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focused)
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .opacity(hovering || focused ? 1 : 0)
            .help("Remove This Page")
            .accessibilityLabel("Remove \(text.isEmpty ? "page" : text)")
        }
        .padding(.leading, inset).padding(.trailing, inset - 28)
        .frame(minHeight: 40)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .onAppear { if text.isEmpty { focused = true } }
    }
}
