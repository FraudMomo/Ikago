import SwiftUI

// MARK: - Appearance mode picker

/// Small window previews make the appearance choice readable before selecting it.
struct AppearanceModePicker: View {
    let state: BrowserState
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                ForEach(ColorMode.allCases) { mode in
                    Button { state.colorMode = mode } label: {
                        VStack(spacing: 6) {
                            ZStack(alignment: .bottomLeading) {
                                preview(mode)
                                if state.colorMode == mode {
                                    Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.white, Color.settingsAccent).padding(4)
                                }
                            }.frame(width: 68, height: 45)
                                .clipShape(RoundedRectangle(cornerRadius: Radius.control))
                                .padding(3)
                                .overlay(RoundedRectangle(cornerRadius: Radius.row).strokeBorder(state.colorMode == mode ? Color.settingsAccent : Color.primary.opacity(0.12), lineWidth: state.colorMode == mode ? 1.5 : 0.7))
                            Text(mode.name).font(.system(size: 11, weight: state.colorMode == mode ? .medium : .regular))
                                .foregroundStyle(state.colorMode == mode ? .primary : .secondary)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(mode.name)
                        .accessibilityAddTraits(state.colorMode == mode ? .isSelected : [])
                }
            }.fixedSize()
            SettingsMenu(selection: Binding(get: { state.colorMode }, set: { state.colorMode = $0 }), options: ColorMode.allCases.map { ($0, $0.name) })
        }
    }

    private func preview(_ mode: ColorMode) -> some View {
        HStack(spacing: 0) {
            if mode != .dark { window(dark: false) }
            if mode != .light { window(dark: true) }
        }
    }
    private func window(dark: Bool) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 2) {
                ForEach(0..<3) { _ in Circle().fill(Color.gray.opacity(0.5)).frame(width: 2, height: 2) }
                Spacer(minLength: 0)
            }.padding(.horizontal, 4).frame(height: 6)
            HStack(spacing: 3) {
                VStack(spacing: 3) {
                    ForEach(0..<3) { _ in Capsule().fill(Color.gray.opacity(0.3)).frame(height: 2) }
                    Spacer(minLength: 0)
                }.frame(width: 10)
                RoundedRectangle(cornerRadius: 3).fill(dark ? Color(white: 0.25) : .white)
            }.padding([.horizontal, .bottom], 4)
        }.background(dark ? Color(white: 0.16) : Color(white: 0.91))
    }
}

// MARK: - Space theme picker

struct SpaceThemePicker: View {
    let state: BrowserState

    private var selectedSpace: SpaceProfile { state.spaces.first { $0.id == state.themeEditingSpaceID } ?? state.activeSpace }

    var body: some View {
        PageRow(title: "Space theme", subtitle: "Colors for \(selectedSpace.name)") {
            VStack(alignment: .trailing, spacing: 8) {
                EditedSpaceMenu(state: state)
                // The same choice as the Space card's (`ColorChoiceRow`): the presets, then a color of your own.
                let current = selectedSpace.resolvedColors
                let preset = SpaceColors.presets.first { $0.colors == current }
                ColorChoiceRow(swatches: SpaceColors.presets.map { .init(id: $0.name, name: $0.name, color: Color(hex: state.isDark ? $0.colors.dark : $0.colors.light)) },
                               selectedID: preset?.name,
                               custom: preset == nil ? Color(hex: state.isDark ? current.dark : current.light) : nil,
                               customStart: current.tint, colors: state.palette,
                               choose: { name in
                                   guard let chosen = SpaceColors.presets.first(where: { $0.name == name }) else { return }
                                   withAnimation(.ikago) { state.setColors(chosen.colors, for: selectedSpace.id) }
                               },
                               chooseCustom: { state.setColors(SpaceColors(tint: $0), for: selectedSpace.id) })
                    .frame(width: 280)
            }
        }
        .onAppear { state.themeEditingSpaceID = nil }  // opening Settings shows the window's own Space
    }
}

// MARK: - Which Space

/// The Space the color settings change: the one this window is in, with its icon, until another is picked here. Switching
/// Space or reopening Settings goes back to the window's own (`BrowserState.themeEditingSpaceID`).
struct EditedSpaceMenu: View {
    let state: BrowserState

    private var selected: SpaceProfile { state.spaces.first { $0.id == state.themeEditingSpaceID } ?? state.activeSpace }

    var body: some View {
        HStack(spacing: 8) {
            SpaceIcon(icon: selected.symbol, size: 12, weight: .medium).foregroundStyle(.secondary)
                .frame(width: 16).contentTransition(.symbolEffect(.replace))
            SettingsMenu(selection: Binding(get: { selected.id }, set: { state.themeEditingSpaceID = $0 }),
                         options: state.spaces.map { space in (space.id, space.name) })
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Space: \(selected.name)")
    }
}
