import AppKit
import SwiftUI

extension Notification.Name {
    /// Debug test driver hook to open or close Ikago Home's Customize panel for screenshots.
    static let ikagoHomeCustomize = Notification.Name("ikago.homeCustomize")
}

/// Interactive customization panel for Ikago Home: visual background gallery with live thumbnails, inline greeting
/// customization (Mac / Custom with live text input / None, and Above / Below), section toggles, and New Tabs behavior.
struct HomeCustomizeCard: View {
    let state: BrowserState
    let pageColors: Palette
    @Binding var imageVersion: Int
    let close: () -> Void

    @State private var customModeSelected = false
    @State private var draftName = ""
    @FocusState private var nameFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var colors: Palette { state.palette.card }
    private var photoOn: Bool { state.browserPreferences.homePhoto == true }
    private var showsFavorites: Bool { state.browserPreferences.homeShowsFavorites ?? true }
    private var showsFrequent: Bool { state.browserPreferences.homeShowsFrequent ?? true }
    private var showsGreeting: Bool { state.browserPreferences.homeGreeting == true }
    private var greetingBelow: Bool { state.browserPreferences.homeGreetingBelow == true }
    private var showsQuote: Bool { state.browserPreferences.homeQuote == true }

    private var customBackground: Bool {
        let prefs = state.browserPreferences
        return prefs.homeBackgroundImage == true || prefs.homeBackgroundColor != nil || prefs.homeBackgroundPreset != nil || photoOn
    }

    private enum BackgroundChoice: Equatable { case plain, preset(HomeBackground.Preset), photo, color, image }

    private var background: BackgroundChoice {
        let prefs = state.browserPreferences
        if photoOn { return .photo }
        if let preset = prefs.homeBackgroundPreset.flatMap(HomeBackground.Preset.init(rawValue:)) { return .preset(preset) }
        if prefs.homeBackgroundImage == true { return .image }
        return prefs.homeBackgroundColor != nil ? .color : .plain
    }

    private enum NameMode: Equatable { case mac, custom, none }

    private var nameMode: NameMode {
        if state.browserPreferences.homeGreetingHidesName == true { return .none }
        if customModeSelected || !(state.browserPreferences.homeGreetingName ?? "").isEmpty { return .custom }
        return .mac
    }

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 12) {
            backgroundSection
            greetingSection
            sectionsGroup
            newTabsRow
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)

        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)
            ViewThatFits(in: .vertical) {
                content
                ScrollView(.vertical, showsIndicators: false) { content }
                    .frame(maxHeight: 500)
            }
        }
        .frame(width: 320)
        .modalSurface(colors)
        .foregroundStyle(colors.text)
        .environment(\.colorScheme, colors.isDark ? .dark : .light)
        .onExitCommand(perform: close)
        .animation(reduceMotion ? nil : .ikagoQuick, value: showsGreeting)
        .animation(reduceMotion ? nil : .ikagoQuick, value: nameMode)
        .animation(reduceMotion ? nil : .ikagoQuick, value: customBackground)
        .onAppear {
            draftName = state.browserPreferences.homeGreetingName ?? ""
            customModeSelected = !draftName.isEmpty && state.browserPreferences.homeGreetingHidesName != true
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Text("Customize Home")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(colors.text)
            Spacer(minLength: 0)
            ModalCloseButton(colors: colors, action: close)
        }
    }

    // MARK: Background Gallery

    private var backgroundSection: some View {
        let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
        return VStack(alignment: .leading, spacing: 8) {
            SiteCardHeading(title: "Background", colors: colors)
            LazyVGrid(columns: columns, spacing: 10) {
                BackgroundSwatch(title: "Plain", selected: background == .plain, colors: colors) {
                    state.palette.pageBackground
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                        )
                } action: {
                    clearBackground()
                    HomeBackground.remove()
                    imageVersion += 1
                }

                ForEach(HomeBackground.Preset.allCases) { preset in
                    BackgroundSwatch(title: preset.name, selected: background == .preset(preset), colors: colors) {
                        if let img = preset.image {
                            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                        } else {
                            Color.secondary.opacity(0.2)
                        }
                    } action: {
                        clearBackground()
                        state.browserPreferences.homeBackgroundPreset = preset.rawValue
                    }
                }

                BackgroundSwatch(title: "Daily Photo", selected: background == .photo, colors: colors) {
                    if let img = HomePhoto.shared.image {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        LinearGradient(colors: [Color(hex: 0x1E3A5F), Color(hex: 0x3B6E8C), Color(hex: 0xC97B63)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay(Image(systemName: "sparkles").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.9)))
                    }
                } action: {
                    clearBackground()
                    HomePhoto.shared.setEnabled(true, in: state)
                }

                BackgroundSwatch(title: "Color…", selected: background == .color, colors: colors) {
                    if let hex = state.browserPreferences.homeBackgroundColor {
                        Color(hex: hex)
                            .overlay(
                                Image(systemName: "paintpalette.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .shadow(color: .black.opacity(0.3), radius: 2)
                            )
                    } else {
                        LinearGradient(colors: [Color(hex: 0xFF6B6B), Color(hex: 0xFFD93D), Color(hex: 0x6BCB77), Color(hex: 0x4D96FF)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                            .opacity(0.85)
                            .overlay(
                                Image(systemName: "paintpalette.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.25), radius: 2)
                            )
                    }
                } action: {
                    SystemColorPanel.shared.show(
                        current: state.browserPreferences.homeBackgroundColor.map { Color(hex: $0) } ?? pageColors.pageBackground
                    ) { color in
                        clearBackground()
                        state.browserPreferences.homeBackgroundColor = color.hexValue
                    }
                }

                BackgroundSwatch(title: "Image…", selected: background == .image, colors: colors) {
                    if let img = HomeBackground.image {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        colors.text.opacity(0.06)
                            .overlay(
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(colors.secondary)
                            )
                    }
                } action: {
                    if HomeBackground.choose() {
                        clearBackground(keepingImage: true)
                        state.browserPreferences.homeBackgroundImage = true
                        imageVersion += 1
                    }
                }
            }

            if customBackground {
                HStack {
                    Label("Blur background", systemImage: "drop.halffull")
                        .font(.system(size: 12))
                        .foregroundStyle(colors.text)
                    Spacer()
                    Toggle("Blur background", isOn: Binding(
                        get: { state.browserPreferences.homeBackgroundBlur == true },
                        set: { state.browserPreferences.homeBackgroundBlur = $0 ? true : nil }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .modalInset(colors, radius: Radius.control)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: Greeting

    private var greetingSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SiteCardHeading(title: "Greeting", colors: colors)
            VStack(alignment: .leading, spacing: 8) {
                toggleRow("Show greeting", isOn: Binding(
                    get: { showsGreeting },
                    set: { state.browserPreferences.homeGreeting = $0 ? true : nil }
                ))

                if showsGreeting {
                    hairline
                    HStack(spacing: 8) {
                        Text("Name").font(.system(size: 12)).foregroundStyle(colors.secondary)
                        Spacer(minLength: 4)
                        HStack(spacing: 2) {
                            let macName = HomeGreeting.firstName
                            let macTitle = macName.isEmpty || macName.count > 10 ? "Mac" : macName
                            segmentPill(macTitle, selected: nameMode == .mac) {
                                customModeSelected = false
                                state.browserPreferences.homeGreetingName = nil
                                state.browserPreferences.homeGreetingHidesName = nil
                            }
                            .help(macName.isEmpty ? "Use your Mac account’s first name" : "Use \(macName)")
                            segmentPill("Custom", selected: nameMode == .custom) {
                                customModeSelected = true
                                state.browserPreferences.homeGreetingHidesName = nil
                                if !draftName.isEmpty {
                                    state.browserPreferences.homeGreetingName = draftName
                                }
                                nameFocused = true
                            }
                            segmentPill("None", selected: nameMode == .none) {
                                customModeSelected = false
                                state.browserPreferences.homeGreetingName = nil
                                state.browserPreferences.homeGreetingHidesName = true
                            }
                        }
                        .padding(2)
                        .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(colors.text.opacity(0.06)))
                    }

                    if nameMode == .custom {
                        HStack(spacing: 6) {
                            TextField("Type a name…", text: $draftName)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .focused($nameFocused)
                                .onChange(of: draftName) { _, newValue in
                                    let clamped = String(newValue.prefix(HomeGreeting.nameLimit))
                                    if clamped != newValue { draftName = clamped }
                                    let trimmed = clamped.trimmingCharacters(in: .whitespacesAndNewlines)
                                    state.browserPreferences.homeGreetingHidesName = nil
                                    state.browserPreferences.homeGreetingName = trimmed.isEmpty ? nil : trimmed
                                }
                            if !draftName.isEmpty {
                                Button {
                                    draftName = ""
                                    state.browserPreferences.homeGreetingName = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(colors.tertiary)
                                }
                                .buttonStyle(.plain)
                                .help("Clear custom name")
                            }
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
                                .fill(colors.isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                        )
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    hairline
                    HStack(spacing: 8) {
                        Text("Position").font(.system(size: 12)).foregroundStyle(colors.secondary)
                        Spacer(minLength: 4)
                        HStack(spacing: 2) {
                            segmentPill("Above Search", selected: !greetingBelow) {
                                state.browserPreferences.homeGreetingBelow = nil
                            }
                            segmentPill("Below Search", selected: greetingBelow) {
                                state.browserPreferences.homeGreetingBelow = true
                            }
                        }
                        .padding(2)
                        .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(colors.text.opacity(0.06)))
                    }
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .modalInset(colors, radius: Radius.card)
        }
    }

    // MARK: Sections & New Tabs

    private var sectionsGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            SiteCardHeading(title: "Sections", colors: colors)
            VStack(alignment: .leading, spacing: 8) {
                toggleRow("Favorites", isOn: Binding(
                    get: { showsFavorites },
                    set: { state.browserPreferences.homeShowsFavorites = $0 ? nil : false }
                ))
                hairline
                toggleRow("Frequently Visited", isOn: Binding(
                    get: { showsFrequent },
                    set: { state.browserPreferences.homeShowsFrequent = $0 ? nil : false }
                ))
                hairline
                toggleRow("Quote of the Day", isOn: Binding(
                    get: { showsQuote },
                    set: { state.browserPreferences.homeQuote = $0 ? true : nil }
                ))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .modalInset(colors, radius: Radius.card)
        }
    }

    private var newTabsRow: some View {
        HStack(spacing: 8) {
            Text("New tabs open")
                .font(.system(size: 12))
                .foregroundStyle(colors.secondary)
            Spacer(minLength: 6)
            CompactMenu(
                value: state.newTabMode.name,
                choices: NewTabMode.allCases.map { mode in
                    MenuChoice(title: mode.name, isOn: mode == state.newTabMode) {
                        state.newTabMode = mode
                    }
                }
            )
            .help("What opens when you create a new tab")
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .modalInset(colors, radius: Radius.control)
    }

    // MARK: Helpers

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).foregroundStyle(colors.text)
            Spacer(minLength: 6)
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
        .frame(minHeight: 20)
    }

    private var hairline: some View {
        Rectangle().fill(Color.primary.opacity(0.06)).frame(height: 0.5)
    }

    private func segmentPill(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        HomeSegmentPill(title: title, selected: selected, colors: colors, action: action)
    }

    private func clearBackground(keepingImage: Bool = false) {
        if photoOn { HomePhoto.shared.setEnabled(false, in: state) }
        state.browserPreferences.homeBackgroundPreset = nil
        state.browserPreferences.homeBackgroundColor = nil
        if !keepingImage { state.browserPreferences.homeBackgroundImage = nil }
    }
}

private struct BackgroundSwatch<Content: View>: View {
    let title: String
    let selected: Bool
    let colors: Palette
    @ViewBuilder let preview: () -> Content
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    preview()
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .clipShape(shape)
                        .overlay(
                            shape.strokeBorder(
                                selected ? colors.ink : Color.primary.opacity(hovering ? 0.2 : 0.08),
                                lineWidth: selected ? 2 : 0.75
                            )
                        )
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(colors.inkInverse, colors.ink)
                            .padding(4)
                    }
                }
                .scaleEffect(hovering ? 1.03 : 1)
                Text(title)
                    .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? colors.text : colors.secondary)
                    .lineLimit(1)
                    .fadeTruncated()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SiteCardPressStyle(scale: 0.96))
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .animation(.ikagoQuick, value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct HomeSegmentPill: View {
    let title: String
    let selected: Bool
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? colors.text : (hovering ? colors.text : colors.secondary))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(
                    RoundedRectangle(cornerRadius: Radius.inner - 2, style: .continuous)
                        .fill(selected ? ModalMetrics.card(colors) : (hovering ? colors.text.opacity(0.05) : .clear))
                        .shadow(color: .black.opacity(selected ? (colors.isDark ? 0.3 : 0.08) : 0), radius: 2, y: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .animation(.ikagoQuick, value: selected)
    }
}
