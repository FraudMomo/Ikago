import SwiftUI

/// What the Live Folder sheet edits: the source, and a token for GitHub if the person types one.
struct LiveFolderDraft: Equatable {
    var kind = LiveSource.Kind.feed
    var feed = ""
    var user = ""
    var token = ""
    var removesToken = false

    init() {}

    init(_ source: LiveSource) {
        kind = source.kind
        if source.kind.isGitHub { user = source.target } else { feed = source.target }
    }

    /// The source typed so far, or nil while it isn't usable.
    var source: LiveSource? { LiveSource.make(kind, typed: kind.isGitHub ? user : feed) }

    /// What can be saved: a usable source, and a token that could be one.
    var canSave: Bool { source != nil && (!kind.isGitHub || GitHubAccess.isUsable(token)) }
}

/// The sheet for New Live Folder and Edit Source: a feed or site, or what GitHub has for a user, and for GitHub an optional
/// token for private repositories (kept sealed on this Mac, sent only to GitHub's API).
struct LiveFolderSheet: View {
    let isEditing: Bool
    let colors: Palette
    let hasToken: Bool
    let onSave: (LiveFolderDraft) -> Void
    let onCancel: () -> Void
    var submitRequest = 0
    @FocusState private var focused: Bool
    @State private var draft: LiveFolderDraft
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(initial: LiveFolderDraft, isEditing: Bool, colors: Palette, hasToken: Bool, submitRequest: Int = 0,
         onSave: @escaping (LiveFolderDraft) -> Void, onCancel: @escaping () -> Void) {
        self.isEditing = isEditing; self.colors = colors; self.hasToken = hasToken; self.submitRequest = submitRequest
        self.onSave = onSave; self.onCancel = onCancel
        _draft = State(initialValue: initial)
    }

    private var isGitHub: Bool { draft.kind.isGitHub }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(isEditing ? "Edit Source" : "New Live Folder", subtitle: "Fills itself with new items and marks them unread",
                       symbol: MenuSymbol.liveFolder, colors: colors, close: onCancel)
            Picker("Source", selection: Binding(get: { isGitHub }, set: { draft.kind = $0 ? .githubAuthored : .feed })) {
                Text("Feed or Site").tag(false)
                Text("GitHub").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden()
            if isGitHub { github } else { feed }
            CardActions {
                Button("Cancel", role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
                    .buttonStyle(InkButtonStyle(colors: colors))
                Button(isEditing ? "Save" : "Create Folder", action: save).keyboardShortcut(.defaultAction)
                    .buttonStyle(InkButtonStyle(colors: colors, prominent: true))
                    .disabled(!draft.canSave)
            }
            .padding(.top, 2)
        }
        .modalCard(colors, width: 400)
        .onAppear { focused = true }
        .onChange(of: submitRequest) { _, _ in save() }
        .animation(reduceMotion ? nil : .ikagoQuick, value: isGitHub)
        .animation(reduceMotion ? nil : .ikagoQuick, value: draft.removesToken)
    }

    private func save() { if draft.canSave { onSave(draft) } }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(colors.secondary)
            content()
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(colors.secondary).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Feed

    private var feed: some View {
        section("Address") {
            TextField("Address", text: $draft.feed, prompt: Text("example.com or example.com/feed.xml"))
                .modalInput(colors).focused($focused).onSubmit(save)
            note("A site's address works: Ikago finds its feed.")
        }
    }

    // MARK: GitHub

    private var github: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("User name") {
                TextField("User name", text: $draft.user, prompt: Text("octocat"))
                    .modalInput(colors).focused($focused).onSubmit(save)
            }
            section("Show") {
                VStack(spacing: 0) {
                    ForEach([LiveSource.Kind.githubAuthored, .githubReviews, .githubAssigned], id: \.self, content: choice)
                }
                .modalInset(colors)
            }
            section("Access token (optional)") { token }
        }
    }

    private func choice(_ kind: LiveSource.Kind) -> some View {
        Button { draft.kind = kind } label: {
            HStack(spacing: 8) {
                Image(systemName: draft.kind == kind ? "largecircle.fill.circle" : "circle").font(.system(size: 12))
                    .foregroundStyle(draft.kind == kind ? colors.text : colors.secondary)
                Text(kind.title).font(.system(size: 13)).foregroundStyle(colors.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(draft.kind == kind ? .isSelected : [])
    }

    @ViewBuilder private var token: some View {
        if hasToken && !draft.removesToken {
            HStack(spacing: 8) {
                Label("A token is saved on this Mac.", systemImage: "key.fill").font(.system(size: 12)).foregroundStyle(colors.text)
                Spacer(minLength: 4)
                Button("Remove") { draft.removesToken = true; draft.token = "" }.buttonStyle(CardLinkButtonStyle(colors: colors))
            }
            SecureField("Replace token", text: $draft.token, prompt: Text("Paste a new token to replace it")).modalInput(colors)
        } else {
            SecureField("Token", text: $draft.token, prompt: Text("For private repositories")).modalInput(colors)
        }
        note("Kept encrypted on this Mac and sent only to api.github.com. Public items need no token.")
    }
}
