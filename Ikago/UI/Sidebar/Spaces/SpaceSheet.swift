import SwiftUI

/// What the Space sheet edits: the Space's name, icon, color, logins and engine.
struct SpaceDraft: Equatable {
    var name = ""
    var symbol = "briefcase.fill"
    var colors: SpaceColors
    var isolated = false
    /// nil follows Ikago's default engine.
    var engine: BrowserEngine?

    init(colors: SpaceColors) { self.colors = colors }

    init(_ space: SpaceProfile) {
        name = space.name
        symbol = space.symbol
        colors = space.resolvedColors
        isolated = space.isolated
        engine = space.engine
    }
}

/// The sheet for a new Space and for Edit Space, one look for both: name, icon, color, the engine its pages open in, and
/// whether it keeps its own logins and cookies.
struct SpaceSheet: View {
    let isEditing: Bool
    let colors: Palette
    let defaultEngine: BrowserEngine
    /// Private windows ignore Space engines, so they don't offer the choice.
    var showsEngine = true
    let onSave: (SpaceDraft) -> Void
    let onCancel: () -> Void
    var submitRequest = 0
    @FocusState private var focused: Bool
    @State private var draft: SpaceDraft
    private let original: SpaceDraft
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(initial: SpaceDraft, isEditing: Bool, colors: Palette, defaultEngine: BrowserEngine, showsEngine: Bool = true,
         submitRequest: Int = 0, onSave: @escaping (SpaceDraft) -> Void, onCancel: @escaping () -> Void) {
        self.isEditing = isEditing; self.colors = colors; self.defaultEngine = defaultEngine; self.showsEngine = showsEngine
        self.submitRequest = submitRequest; self.onSave = onSave; self.onCancel = onCancel
        original = initial
        _draft = State(initialValue: initial)
    }

    private var canSave: Bool { !draft.name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: isEditing ? "Edit Space" : "New Space", subtitle: isEditing ? "Name, look and engine" : "A place for your tabs",
                       colors: colors, close: onCancel) {
                SpaceIcon(icon: draft.symbol, size: 13, weight: .medium).foregroundStyle(colors.text.opacity(0.8))
            }
            section("Name") {
                TextField("Name", text: $draft.name, prompt: Text("Work, Study, Side Project…"))
                    .modalInput(colors).focused($focused)
                    .onSubmit(save)
            }
            IconChoiceGrid(selected: draft.symbol, tint: colors.text, colors: colors) { draft.symbol = $0 }
            section("Color") { colorRow }
            if showsEngine { section("Engine") { engineRow } }
            logins
            CardActions {
                Button("Cancel", role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
                    .buttonStyle(InkButtonStyle(colors: colors))
                Button(isEditing ? "Save" : "Create Space", action: save).keyboardShortcut(.defaultAction)
                    .buttonStyle(InkButtonStyle(colors: colors, prominent: true))
                    .disabled(!canSave)
            }
            .padding(.top, 2)
        }
        .modalCard(colors, width: 400)
        .onAppear { focused = !isEditing }
        .onChange(of: submitRequest) { _, _ in save() }
        .animation(reduceMotion ? nil : .ikagoQuick, value: draft.engine)
        .animation(reduceMotion ? nil : .ikagoQuick, value: draft.isolated)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(colors.secondary)
            content()
        }
    }

    // MARK: Color

    /// The presets as this mode shows them, then a color of the person's own, from which both tints are made.
    private var colorRow: some View {
        let preset = SpaceColors.presets.first { $0.colors == draft.colors }
        return ColorChoiceRow(swatches: SpaceColors.presets.map { .init(id: $0.name, name: $0.name, color: Color(hex: colors.isDark ? $0.colors.dark : $0.colors.light)) },
                              selectedID: preset?.name,
                              custom: preset == nil ? Color(hex: colors.isDark ? draft.colors.dark : draft.colors.light) : nil,
                              customStart: draft.colors.tint, colors: colors,
                              choose: { name in if let chosen = SpaceColors.presets.first(where: { $0.name == name }) { draft.colors = chosen.colors } },
                              chooseCustom: { draft.colors = SpaceColors(tint: $0) })
    }

    // MARK: Engine

    private var engineRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                engineTile(nil)
                engineTile(.webkit)
                engineTile(.chromium)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Sites you’ve set to an engine in Settings still open in that engine.")
                if draft.engine == .chromium, !BrowserRuntime.runs(.chromium) {
                    Text("Chromium starts the next time you open Ikago.")
                }
            }
            .font(.system(size: 11)).foregroundStyle(colors.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func engineTile(_ engine: BrowserEngine?) -> some View {
        let selected = draft.engine == engine
        let shown = engine ?? defaultEngine
        return Button { draft.engine = engine } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    EngineLogo(engine: shown, size: 20)
                    Spacer(minLength: 0)
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(colors.ink)
                        .opacity(selected ? 1 : 0)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(engine == nil ? "Ikago’s default" : shown.title).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(colors.text).lineLimit(1)
                    Text(engine == nil ? shown.title : shown.tagline).font(.system(size: 10.5))
                        .foregroundStyle(colors.secondary).lineLimit(1)
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                .fill(colors.text.opacity(selected ? 0.12 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(engine == nil ? "Ikago’s default (\(shown.title))" : shown.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Logins

    private var logins: some View {
        Toggle(isOn: $draft.isolated) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Separate logins and cookies").font(.system(size: 13)).foregroundStyle(colors.text)
                Text(isEditing && draft.isolated != original.isolated
                     ? "This Space’s pages reload to switch their logins."
                     : "Keep this Space’s accounts separate.")
                    .font(.system(size: 11)).foregroundStyle(colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch).controlSize(.small)
    }

    private func save() {
        var result = draft
        result.name = String(draft.name.trimmingCharacters(in: .whitespaces).prefix(40))
        guard !result.name.isEmpty else { return onCancel() }
        onSave(result)
    }
}
