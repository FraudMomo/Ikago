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

/// The Space's colors in one row: first its light and dark colors, each in Ikago's own picker (`CustomColorPicker`), and
/// Reset to the standard colors; under them the presets, which set both modes at once.
struct SpaceThemePicker: View {
    let state: BrowserState

    private var selectedSpace: SpaceProfile { state.spaces.first { $0.id == state.themeEditingSpaceID } ?? state.activeSpace }

    var body: some View {
        let current = selectedSpace.resolvedColors
        PageRow(title: "Space theme", subtitle: "Colors for \(selectedSpace.name) in light and dark mode") {
            VStack(alignment: .trailing, spacing: 10) {
                EditedSpaceMenu(state: state)
                HStack(spacing: 8) {
                    ModeColorButton(title: "Light", color: Color(hex: current.light)) { set(\.light, $0) }
                    ModeColorButton(title: "Dark", color: Color(hex: current.dark)) { set(\.dark, $0) }
                    Button("Reset") { withAnimation(.ikago) { state.setColors(.standard, for: selectedSpace.id) } }
                        .disabled(current == .standard)
                }
                let preset = SpaceColors.presets.first { $0.colors == current }
                ColorChoiceRow(swatches: SpaceColors.presets.map { .init(id: $0.name, name: $0.name, color: Color(hex: state.isDark ? $0.colors.dark : $0.colors.light)) },
                               selectedID: preset?.name, custom: nil, colors: state.palette,
                               choose: { name in
                                   guard let chosen = SpaceColors.presets.first(where: { $0.name == name }) else { return }
                                   withAnimation(.ikago) { state.setColors(chosen.colors, for: selectedSpace.id) }
                               },
                               chooseCustom: nil)
                    .frame(width: 250)
            }
            .fixedSize()
        }
        .onAppear { state.themeEditingSpaceID = nil }  // opening Settings shows the window's own Space
    }

    private func set(_ key: WritableKeyPath<SpaceColors, UInt32>, _ color: Color) {
        var colors = selectedSpace.resolvedColors
        colors[keyPath: key] = color.hexValue
        state.setColors(colors, for: selectedSpace.id)
    }
}

/// One mode's color, opening Ikago's color picker under it.
private struct ModeColorButton: View {
    let title: String
    let color: Color
    let change: (Color) -> Void
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 16, height: 16).overlay(Circle().strokeBorder(Color.primary.opacity(0.15)))
                Text(title).font(.system(size: 12))
            }
            .padding(.horizontal, 9).frame(height: 28)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).fixedSize()
        .accessibilityLabel("\(title) color")
        .popover(isPresented: $picking, arrowEdge: .bottom) {
            CustomColorPicker(start: color, onChange: change)
        }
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
