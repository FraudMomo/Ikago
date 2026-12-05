import AppKit
import SwiftUI

/// How every editor picks a color (a group's, a Space's, Settings' Space theme): a row of preset swatches, then a
/// rainbow swatch that opens `CustomColorPicker`. The rainbow shows the custom color in its middle while one is in use.
struct ColorChoiceRow: View {
    struct Swatch: Identifiable {
        let id: String
        let name: String
        /// nil: "no color", drawn as an empty circle with a slash.
        let color: Color?
    }

    let swatches: [Swatch]
    /// The preset in use; nil when the custom color is (or nothing is).
    let selectedID: String?
    /// The custom color in use, nil while a preset is chosen.
    let custom: Color?
    /// Where the custom picker starts: the custom color it stands for, or a first suggestion.
    var customStart: Color = .blue
    let colors: Palette
    /// Names each swatch's place for the test driver ("<id>-color-<swatch>", "none" for no color).
    var layoutID: String?
    var size: CGFloat = 22
    let choose: (String) -> Void
    /// nil: presets only, no rainbow swatch (Settings' Space theme picks custom colors per mode instead).
    let chooseCustom: ((Color) -> Void)?
    @State private var picking = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(swatches) { swatch in
                button(selected: selectedID == swatch.id && custom == nil, label: swatch.name,
                       layout: layoutID.map { "\($0)-color-\(swatch.id.isEmpty ? "none" : swatch.id)" }) { choose(swatch.id) } content: {
                    if let color = swatch.color {
                        Circle().fill(color)
                    } else {
                        Circle().fill(colors.hover)
                            .overlay(Image(systemName: "nosign").font(.system(size: size * 0.5)).foregroundStyle(colors.secondary))
                    }
                }
            }
            if let chooseCustom {
                button(selected: custom != nil, label: "Custom Color", layout: layoutID.map { "\($0)-color-custom" }) { picking = true } content: {
                    Circle().fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .teal, .blue, .purple, .pink, .red], center: .center))
                        .overlay { if let custom { Circle().fill(custom).padding(size * 0.22) } }
                }
                .popover(isPresented: $picking, arrowEdge: .bottom) {
                    CustomColorPicker(start: customStart, onChange: chooseCustom)
                }
            }
        }
    }

    private func button<Content: View>(selected: Bool, label: String, layout: String?, action: @escaping () -> Void,
                                       @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content().frame(width: size, height: size)
                .padding(3)
                .overlay(Circle().strokeBorder(colors.text.opacity(selected ? 0.7 : 0), lineWidth: 1.5))
                .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .recordLayout(layout ?? "", enabled: layout != nil)
    }
}

/// Ikago's own color picker, in a popover: a field of hues and their strength, a brightness slider, the hex code, and
/// Done. Every change is handed on as it happens, so the thing being colored previews it.
struct CustomColorPicker: View {
    let onChange: (Color) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var hue: Double
    @State private var saturation: Double
    @State private var brightness: Double
    @State private var hex: String

    init(start: Color, onChange: @escaping (Color) -> Void) {
        self.onChange = onChange
        let ns = NSColor(start).usingColorSpace(.sRGB) ?? .systemBlue
        _hue = State(initialValue: ns.hueComponent)
        _saturation = State(initialValue: ns.saturationComponent)
        _brightness = State(initialValue: ns.brightnessComponent)
        _hex = State(initialValue: String(format: "%06X", start.hexValue))
    }

    private var color: Color { Color(hue: hue, saturation: saturation, brightness: brightness) }
    private static let rainbow = Gradient(colors: stride(from: 0.0, through: 1.0, by: 1.0 / 12).map { Color(hue: $0, saturation: 1, brightness: 1) })

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            field
            brightnessSlider
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 22, height: 22).overlay(Circle().strokeBorder(Color.primary.opacity(0.15)))
                Text("#").foregroundStyle(.secondary)
                TextField("RRGGBB", text: $hex).textFieldStyle(.roundedBorder).frame(width: 82)
                    .onSubmit(applyHex)
                    .onChange(of: hex) { _, _ in applyHex() }
                Spacer(minLength: 0)
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    /// Hue across, strength down: full color at the top, toward white at the bottom.
    private var field: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(gradient: Self.rainbow, startPoint: .leading, endPoint: .trailing))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0), .white], startPoint: .top, endPoint: .bottom)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black.opacity(1 - brightness)))
                Circle().strokeBorder(.white, lineWidth: 2.5).shadow(color: .black.opacity(0.35), radius: 2)
                    .frame(width: 16, height: 16)
                    .offset(x: hue * size.width - 8, y: (1 - saturation) * size.height - 8)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                hue = min(max(value.location.x / size.width, 0), 0.999)
                saturation = 1 - min(max(value.location.y / size.height, 0), 1)
                changed()
            })
        }
        .frame(height: 130)
        .accessibilityElement()
        .accessibilityLabel("Color")
        .accessibilityValue(String(format: "#%06X", color.hexValue))
    }

    private var brightnessSlider: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: [.black, Color(hue: hue, saturation: saturation, brightness: 1)],
                                              startPoint: .leading, endPoint: .trailing))
                Circle().fill(color).overlay(Circle().strokeBorder(.white, lineWidth: 2.5)).shadow(color: .black.opacity(0.35), radius: 2)
                    .frame(width: 16, height: 16)
                    .offset(x: brightness * (width - 16))
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                brightness = min(max((value.location.x - 8) / (width - 16), 0), 1)
                changed()
            })
        }
        .frame(height: 16)
        .accessibilityElement()
        .accessibilityLabel("Brightness")
        .accessibilityValue("\(Int(brightness * 100)) percent")
        .accessibilityAdjustableAction { direction in
            brightness = min(max(brightness + (direction == .increment ? 0.05 : -0.05), 0), 1)
            changed()
        }
    }

    private func changed() {
        hex = String(format: "%06X", color.hexValue)
        onChange(color)
    }

    private func applyHex() {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard cleaned.count == 6, let number = UInt32(cleaned, radix: 16), number != color.hexValue else { return }
        set(Color(hex: number))
    }

    private func set(_ picked: Color) {
        let ns = NSColor(picked).usingColorSpace(.sRGB) ?? .systemBlue
        hue = ns.hueComponent; saturation = ns.saturationComponent; brightness = ns.brightnessComponent
        changed()
    }
}

/// The system color panel, for Home's background color: each pick is handed to `onPick`.
@MainActor
final class SystemColorPanel: NSObject {
    static let shared = SystemColorPanel()
    private var onPick: ((Color) -> Void)?

    func show(current: Color, onPick: @escaping (Color) -> Void) {
        self.onPick = onPick
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.setTarget(self)
        panel.setAction(#selector(picked(_:)))
        panel.color = NSColor(current)
        panel.orderFront(nil)
    }

    @objc private func picked(_ panel: NSColorPanel) { onPick?(Color(nsColor: panel.color)) }
}

extension SpaceColors {
    /// A Space's light and dark tints from one chosen color, in the presets' range: a pale wash for light mode and a deep
    /// one for dark, so text on the sidebar stays readable whatever was picked.
    init(tint: Color) {
        let ns = NSColor(tint).usingColorSpace(.sRGB) ?? .gray
        let hue = ns.hueComponent, strength = ns.saturationComponent
        func hex(_ saturation: CGFloat, _ brightness: CGFloat) -> UInt32 {
            Color(hue: hue, saturation: saturation, brightness: brightness).hexValue
        }
        self.init(light: hex(0.06 + 0.24 * strength, 0.93), dark: hex(0.1 + 0.5 * strength, 0.33))
    }

    /// The color a Space's custom tints stand for (the one `init(tint:)` would make them from), for the picker to start at.
    var tint: Color {
        let ns = NSColor(hex: dark).usingColorSpace(.sRGB) ?? .gray
        return Color(hue: ns.hueComponent, saturation: min(max((ns.saturationComponent - 0.1) / 0.5, 0), 1), brightness: 0.85)
    }
}
