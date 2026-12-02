import SwiftUI

/// A group's icon and color, with a live preview in the header; Done saves both. The same pieces as the Space card
/// (`IconChoiceGrid`, `ColorChoiceRow`), so a group and a Space are styled the same way.
struct GroupAppearanceEditor: View {
    let folder: TabFolder
    let state: BrowserState
    let close: () -> Void
    @State private var icon: String?
    @State private var tag: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(folder: TabFolder, state: BrowserState, close: @escaping () -> Void) {
        self.folder = folder; self.state = state; self.close = close
        _icon = State(initialValue: folder.icon); _tag = State(initialValue: folder.tag)
    }
    private var colors: Palette { state.palette.card }
    private var preview: TabFolder { var value = folder; value.icon = icon; value.tag = tag; return value }
    private var color: Color { preview.color ?? colors.text }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: folder.name, subtitle: "Icon and color", colors: colors, close: close, closeLabel: "Cancel") {
                FolderIcon(folder: preview, colors: colors, size: 14)
            }
            IconChoiceGrid(selected: icon ?? preview.symbolIcon, tint: color, colors: colors, layoutID: "group-editor") { choice in
                icon = choice == "folder.fill" ? nil : choice
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Color").font(.system(size: 12, weight: .medium)).foregroundStyle(colors.secondary)
                ColorChoiceRow(swatches: [.init(id: "", name: "No Color", color: nil)]
                                   + FolderTag.allCases.map { .init(id: $0.rawValue, name: $0.name, color: $0.color) },
                               selectedID: preview.tagValue?.rawValue ?? (tag == nil ? "" : nil),
                               custom: preview.customColor, customStart: preview.customColor ?? .blue,
                               colors: colors, layoutID: "group-editor",
                               choose: { tag = $0.isEmpty ? nil : $0 },
                               chooseCustom: { tag = String(format: "#%06X", $0.hexValue) })
            }
            CardActions {
                Button("Reset") { icon = nil; tag = nil }.buttonStyle(CardLinkButtonStyle(colors: colors))
            } trailing: {
                Button("Cancel", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                    .buttonStyle(InkButtonStyle(colors: colors))
                    .recordLayout("group-editor-cancel")
                Button("Done", action: save).keyboardShortcut(.defaultAction)
                    .buttonStyle(InkButtonStyle(colors: colors, prominent: true))
                    .recordLayout("group-editor-done")
            }
            .padding(.top, 2)
        }
        .modalCard(colors, width: 400)
        .onExitCommand(perform: close)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: icon)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: tag)
        .recordLayout("group-appearance-editor")
    }

    private func save() {
        withAnimation(reduceMotion ? nil : .ikagoQuick) {
            state.setFolderIcon(folder.id, to: icon)
            state.setFolderColor(folder.id, to: tag)
            close()
        }
    }
}
