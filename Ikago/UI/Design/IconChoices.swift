import AppKit
import SwiftUI

/// How every editor picks an icon (a group's, a Space's): the same symbols in the same grid, and an emoji of the
/// person's own from the system's picker.
struct IconChoiceGrid: View {
    /// The icon in use: a symbol name or an emoji.
    let selected: String
    /// The color a chosen symbol is drawn in.
    let tint: Color
    let colors: Palette
    /// Names each symbol's place for the test driver ("<id>-icon-<symbol>").
    var layoutID: String?
    let choose: (String) -> Void

    /// The symbols offered, groups' and Spaces' alike.
    static let symbols: [(name: String, symbol: String)] = [
        ("Folder", "folder.fill"), ("Star", "star.fill"), ("Heart", "heart.fill"), ("Bookmark", "bookmark.fill"),
        ("Work", "briefcase.fill"), ("Home", "house.fill"), ("Book", "book.fill"), ("School", "graduationcap.fill"),
        ("Code", "chevron.left.forwardslash.chevron.right"), ("Design", "paintbrush.pointed.fill"), ("Chart", "chart.bar.fill"),
        ("Shopping", "cart.fill"), ("Travel", "airplane"), ("Music", "music.note"), ("Video", "play.rectangle.fill"),
        ("Games", "gamecontroller.fill"), ("News", "newspaper.fill"), ("Chat", "bubble.left.fill"), ("Idea", "lightbulb.fill"),
        ("Nature", "leaf.fill"), ("Fire", "flame.fill"), ("Bolt", "bolt.fill"), ("Sparkles", "sparkles"), ("Globe", "globe"),
    ]

    /// An icon that isn't a symbol is an emoji.
    static func isSymbol(_ icon: String) -> Bool { NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Icon").font(.system(size: 12, weight: .medium)).foregroundStyle(colors.secondary)
                Spacer()
                if !Self.isSymbol(selected) {
                    Text(selected).font(.system(size: 15)).accessibilityLabel("Emoji \(selected)")
                }
                EmojiPickerButton { choose($0) }.frame(width: 92, height: 22)
                    .recordLayout(layoutID.map { "\($0)-emoji" } ?? "", enabled: layoutID != nil)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
                ForEach(Self.symbols, id: \.symbol) { choice in
                    // Older Spaces use the outline form of a symbol the grid offers filled.
                    let isSelected = choice.symbol == selected || choice.symbol == selected + ".fill"
                    Button { choose(choice.symbol) } label: {
                        Image(systemName: choice.symbol).font(.system(size: 14, weight: .medium))
                            .foregroundStyle(isSelected ? tint : colors.secondary)
                            .frame(maxWidth: .infinity).frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                .fill(isSelected ? tint.opacity(0.16) : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(choice.name)
                    .accessibilityLabel(choice.name)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .recordLayout(layoutID.map { "\($0)-icon-\(choice.symbol)" } ?? "", enabled: layoutID != nil)
                }
            }
            .padding(4)
            .modalInset(colors, radius: Radius.row)
        }
    }
}

/// A Space's icon wherever it shows: its symbol, or its emoji.
struct SpaceIcon: View {
    let icon: String
    var size: CGFloat = 12
    var weight: Font.Weight = .regular

    var body: some View {
        if IconChoiceGrid.isSymbol(icon) {
            Image(systemName: icon).font(.system(size: size, weight: weight))
        } else {
            Text(icon).font(.system(size: size + 1))
        }
    }
}

/// A Space in a menu: its symbol beside its name, or its emoji before it (menus draw symbols only).
struct SpaceMenuLabel: View {
    let space: SpaceProfile

    var body: some View {
        if IconChoiceGrid.isSymbol(space.symbol) {
            Label(space.name, systemImage: space.symbol)
        } else {
            Text("\(space.symbol)  \(space.name)")
        }
    }
}
