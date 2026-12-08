import SwiftUI
import AppKit

// MARK: - Folder label
/// Shared group typography with a choice of a small marker or a softly colored pill.
struct FolderLabel: View {
    let folder: TabFolder
    let colors: Palette
    var size: CGFloat = 12
    var isActive = false
    var style: GroupLabelStyle = .minimal

    var body: some View {
        Group {
            if style != .minimal {
                HStack(spacing: 5) {
                    FolderIcon(folder: folder, colors: colors, size: size - 2)
                    title
                }
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill((folder.tagValue?.color ?? colors.tertiary)
                        .opacity(colors.isDark ? 0.28 : 0.22)))
            } else {
                HStack(spacing: 7) {
                    FolderIcon(folder: folder, colors: colors, size: size)
                    title
                }
            }
        }
    }

    private var title: some View {
        Text(folder.name)
            .fadeTruncated()
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(isActive || style != .minimal ? colors.text : colors.secondary)
    }
}

/// A group's icon: its emoji, or a symbol (a folder unless chosen) in the group's color.
struct FolderIcon: View {
    let folder: TabFolder
    let colors: Palette
    var size: CGFloat = 12
    /// The symbol's color where the group's own color would vanish (on its colored Top Tabs chip); nil: the group's color.
    var symbolColor: Color? = nil

    var body: some View {
        Group {
            if let emoji = folder.emojiIcon {
                Text(emoji).font(.system(size: size + 1))
            } else {
                Image(systemName: folder.symbolIcon)
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(folder.role == .agents ? AnyShapeStyle(AgentsGradient.linear) : AnyShapeStyle(symbolColor ?? folder.color ?? colors.secondary))
                    .recordLayout("folder-icon-symbol-\(folder.id)")
            }
        }
        .frame(width: size + 5, height: size + 4)
        .accessibilityHidden(true)
    }
}

extension TabFolder {
    /// The chosen icon when it is an emoji (anything that isn't an SF Symbol name).
    var emojiIcon: String? {
        guard let icon, !icon.isEmpty, NSImage(systemSymbolName: icon, accessibilityDescription: nil) == nil else { return nil }
        return icon
    }

    var symbolIcon: String {
        guard let icon, NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil else {
            return role == .agents ? "sparkles" : live != nil ? MenuSymbol.liveFolder : "folder.fill"
        }
        return icon
    }
}

extension TabFolder {
    func disclosureValue(count: Int) -> String {
        "\(isOpen ? "Expanded" : "Collapsed"), \(count) \(count == 1 ? "tab" : "tabs")"
    }

}

// MARK: - Folder tag color
extension FolderTag {
    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: .teal
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .gray: .gray
        }
    }
}

extension TabFolder {
    var tagValue: FolderTag? { tag.flatMap(FolderTag.init(rawValue:)) }

    /// A color of the person's own ("#RRGGBB" in `tag`). Outside data: anything else is no color.
    var customColor: Color? {
        guard let tag, tag.hasPrefix("#"), tag.count == 7, let value = UInt32(tag.dropFirst(), radix: 16) else { return nil }
        return Color(hex: value)
    }

    /// The group's color, a preset's or its own; nil for a plain group.
    var color: Color? { tagValue?.color ?? customColor }

    /// Whether text on the group's color reads better dark (yellow, orange and other light colors).
    var colorIsLight: Bool {
        if let tagValue { return [.yellow, .orange].contains(tagValue) }
        guard let customColor, let rgb = NSColor(customColor).usingColorSpace(.sRGB) else { return false }
        return 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent > 0.6
    }
}
