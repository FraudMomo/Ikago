import SwiftUI

@MainActor @Observable
final class IntegratedTextPrompt: Identifiable {
    let id = UUID()
    let title: String
    let placeholder: String
    var text: String
    /// The longest name taken.
    let limit: Int
    /// An empty field is an answer ("") rather than the placeholder's value, or nothing.
    let allowsEmpty: Bool
    private var completion: ((String?) -> Void)?
    init(title: String, placeholder: String, text: String = "", limit: Int = 60, allowsEmpty: Bool = false,
         completion: @escaping (String?) -> Void) {
        self.title = title; self.placeholder = placeholder; self.text = text
        self.limit = limit; self.allowsEmpty = allowsEmpty; self.completion = completion
    }
    func finish(_ value: String?) { let reply = completion; completion = nil; reply?(value) }
    func confirm() { finish(Self.confirmed(text, placeholder: placeholder, limit: limit, allowsEmpty: allowsEmpty)) }
    /// What Done answers for the typed `text`: trimmed and cut to `limit`; for nothing typed, "" when allowed, else the
    /// placeholder (nil when it has none).
    static func confirmed(_ text: String, placeholder: String, limit: Int, allowsEmpty: Bool) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return allowsEmpty ? "" : (placeholder.isEmpty ? nil : placeholder) }
        return String(value.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct IntegratedEditors: View {
    let state: BrowserState
    let chrome: ChromeModel
    weak var commands: BrowserCommands?
    @FocusState private var focused: Bool
    var body: some View {
        if let prompt = chrome.textPrompt {
            backdrop { prompt.confirm() }
            VStack(alignment: .leading, spacing: 16) {
                ModalHeading(title: prompt.title, colors: state.palette.card) { prompt.finish(nil) }
                TextField(prompt.placeholder.isEmpty ? "Name" : prompt.placeholder,
                          text: Binding(get: { prompt.text }, set: { prompt.text = $0 }))
                    .modalInput(state.palette.card).focused($focused)
                    .onSubmit { prompt.confirm() }
                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel") { prompt.finish(nil) }.buttonStyle(ModalButtonStyle(colors: state.palette.card))
                    Button("Done") { prompt.confirm() }.buttonStyle(ModalButtonStyle(colors: state.palette.card, primary: true))
                        .keyboardShortcut(.defaultAction)
                }
            }.modalCard(state.palette.card, width: 380)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onAppear { focused = true }.onExitCommand { prompt.finish(nil) }
        }
        if chrome.showManageSpaces && !chrome.showNewSpace && chrome.editSpaceID == nil {
            backdrop { chrome.showManageSpaces = false }
            ManageSpacesCard(state: state, commands: commands) { chrome.showManageSpaces = false }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        if chrome.showNewSpace {
            backdrop { chrome.spaceSubmitRequest += 1 }
            SpaceSheet(initial: SpaceDraft(colors: state.nextSpaceColors), isEditing: false, colors: state.palette.card,
                       defaultEngine: state.browserPreferences.preferredEngine, showsEngine: !state.isPrivate,
                       submitRequest: chrome.spaceSubmitRequest, onSave: { draft in
                state.createSpace(name: draft.name, symbol: draft.symbol, isolated: draft.isolated, colors: draft.colors, engine: draft.engine)
                chrome.showNewSpace = false
            }, onCancel: { chrome.showNewSpace = false })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        if let id = chrome.editSpaceID, let space = state.spaces.first(where: { $0.id == id }) {
            backdrop { chrome.editSpaceID = nil }
            SpaceSheet(initial: SpaceDraft(space), isEditing: true, colors: state.palette.card,
                       defaultEngine: state.browserPreferences.preferredEngine, showsEngine: !state.isPrivate,
                       onSave: { draft in save(draft, to: space); chrome.editSpaceID = nil },
                       onCancel: { chrome.editSpaceID = nil })
                .id(id).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        if let request = chrome.liveFolderSheet {
            let editing = request.folderID.flatMap { id in state.folders.first { $0.id == id } }
            backdrop { chrome.liveFolderSubmitRequest += 1 }
            LiveFolderSheet(initial: editing?.live.map(LiveFolderDraft.init) ?? LiveFolderDraft(), isEditing: editing != nil,
                            colors: state.palette.card, hasToken: GitHubAccess.hasToken, submitRequest: chrome.liveFolderSubmitRequest,
                            onSave: { draft in saveLiveFolder(draft, editing: editing); chrome.liveFolderSheet = nil },
                            onCancel: { chrome.liveFolderSheet = nil })
                .id(request.id).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        if let id = chrome.editFolderID, let folder = state.folders.first(where: { $0.id == id }) {
            backdrop { chrome.editFolderID = nil }
            GroupAppearanceEditor(folder: folder, state: state) { chrome.editFolderID = nil }
                .id(id).transition(.opacity.combined(with: .scale(scale: 0.97)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    /// Applies Edit Space: look first, then logins (which puts the Space's pages to sleep before the switch), then the
    /// engine, so its sign-ins move from the store the Space ends up with.
    private func save(_ draft: SpaceDraft, to space: SpaceProfile) {
        state.updateSpace(space.id, name: draft.name, symbol: draft.symbol, colors: draft.colors)
        if draft.isolated != space.isolated { commands?.setSpaceShared(space.id, shared: !draft.isolated) }
        state.setSpaceEngine(draft.engine, for: space.id)
    }
    /// Creates the folder, or changes the source of the one edited; a typed token is sealed first, so the first refresh uses it.
    private func saveLiveFolder(_ draft: LiveFolderDraft, editing folder: TabFolder?) {
        guard let source = draft.source else { return }
        if draft.kind.isGitHub {
            if draft.removesToken { GitHubAccess.remove() }
            if !draft.token.isEmpty { GitHubAccess.save(draft.token) }
        }
        if let folder { state.setLiveSource(folder.id, to: source) } else { state.createLiveFolder(source) }
    }
    private func backdrop(_ action: @escaping () -> Void) -> some View {
        Color.black.opacity(state.isDark ? 0.24 : 0.1).ignoresSafeArea().onTapGesture(perform: action).transition(.opacity)
    }
}
