import AppKit
import SwiftUI

/// Copies passwords with concealed/transient pasteboard markers so clipboard managers and Universal Clipboard skip
/// them, and clears the pasteboard after 60 seconds unless the person copied something else since.
@MainActor
enum PasswordClipboard {
    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static var clearTask: Task<Void, Never>?

    static func copySecret(_ value: String) {
        let board = NSPasteboard.general
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(value, forType: .string)
        item.setData(Data(), forType: concealed)
        item.setData(Data(), forType: transient)
        board.writeObjects([item])
        let expected = board.changeCount
        clearTask?.cancel()
        clearTask = Task {
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled, NSPasteboard.general.changeCount == expected else { return }
            NSPasteboard.general.clearContents()
        }
    }

    static func copyPlain(_ value: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(value, forType: .string)
    }
}

/// Deterministic rounded-square monogram tile for a saved login's domain.
struct SiteMonogram: View {
    let site: String
    var size: CGFloat = 30

    private static let hues: [Color] = [
        Color(hex: 0x3B82F6), Color(hex: 0x6366F1), Color(hex: 0x8B5CF6), Color(hex: 0xEC4899),
        Color(hex: 0xF43F5E), Color(hex: 0xF97316), Color(hex: 0x10B981), Color(hex: 0x14B8A6),
    ]

    private var color: Color {
        var hash: UInt64 = 14695981039346656037
        for byte in site.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        return Self.hues[Int(hash % UInt64(Self.hues.count))]
    }

    private var letter: String {
        let domain = PublicSuffix.registrableDomain(site)
        return String((domain.first ?? site.first ?? "?")).uppercased()
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(color.opacity(0.16))
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(color.opacity(0.24), lineWidth: 0.75)
            Text(letter)
                .font(.system(size: size * 0.46, weight: .semibold, design: .rounded))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Small icon action button with a crisp hover fill and tooltip.
struct PasswordIconButton: View {
    let symbol: String
    let help: String
    var tint: Color = .secondary
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hovering ? .primary : tint)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Inspects a saved login: reveals or copies its password after Touch ID, auto-hides the plaintext after 30 seconds
/// or when Ikago goes to the background, and leads to Edit or Delete (with confirmation).
struct LoginDetailSheet: View {
    let login: PasswordVault.Login
    let colors: Palette
    let onEdit: (PasswordVault.Login, String) -> Void
    let onDelete: (PasswordVault.Login) -> Void
    let onDismiss: () -> Void

    @State private var revealedPassword: String?
    @State private var hideTask: Task<Void, Never>?
    @State private var copiedField: String?
    @State private var copiedTask: Task<Void, Never>?
    @State private var confirmingDelete = false
    @State private var statusMessage: String?

    private var unexported: Bool { login.savedHere == true && login.exported == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                SiteMonogram(site: login.site, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(login.title ?? login.site)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                        if unexported {
                            Text("Only in Ikago")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.settingsAccent)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Color.settingsAccent.opacity(0.12)))
                        }
                    }
                    Text(login.site)
                        .font(.system(size: 12))
                        .foregroundStyle(colors.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
            }

            VStack(spacing: 0) {
                detailRow(label: "Website") {
                    Text(login.site)
                        .font(.system(size: 13))
                        .textSelection(.enabled)
                        .lineLimit(1)
                } trailing: {
                    copyButton(field: "website", help: "Copy website") {
                        PasswordClipboard.copyPlain("https://" + login.site)
                        flashCopied("website", message: nil)
                    }
                }
                Divider().opacity(0.45)
                detailRow(label: "Username") {
                    Text(login.username.isEmpty ? "No username" : login.username)
                        .font(.system(size: 13))
                        .foregroundStyle(login.username.isEmpty ? colors.secondary : colors.text)
                        .textSelection(.enabled)
                        .lineLimit(1)
                } trailing: {
                    if !login.username.isEmpty {
                        copyButton(field: "username", help: "Copy username") {
                            PasswordClipboard.copyPlain(login.username)
                            flashCopied("username", message: nil)
                        }
                    }
                }
                Divider().opacity(0.45)
                detailRow(label: "Password") {
                    if let revealedPassword {
                        Text(revealedPassword)
                            .font(.system(size: 13, design: .monospaced))
                            .textSelection(.enabled)
                            .lineLimit(2)
                    } else {
                        Text("••••••••••••")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(colors.secondary)
                            .accessibilityLabel("Hidden password")
                    }
                } trailing: {
                    HStack(spacing: 2) {
                        PasswordIconButton(
                            symbol: revealedPassword == nil ? "eye" : "eye.slash",
                            help: revealedPassword == nil ? "Reveal password" : "Hide password"
                        ) { toggleReveal() }
                        copyButton(field: "password", help: "Copy password") { copyPassword() }
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(SettingsColors.card(colors))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Color.primary.opacity(colors.isDark ? 0.12 : 0.08), lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 4) {
                if let statusMessage {
                    Text(statusMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(colors.secondary)
                }
                Text(metadataLine)
                    .font(.system(size: 11))
                    .foregroundStyle(colors.secondary.opacity(0.85))
            }

            HStack(spacing: 8) {
                Button("Delete…", role: .destructive) { confirmingDelete = true }
                    .buttonStyle(SettingsButtonStyle())
                Spacer()
                Button("Edit…") { beginEdit() }
                    .buttonStyle(SettingsButtonStyle())
                Button("Done") { clearSecret(); onDismiss() }
                    .buttonStyle(SettingsButtonStyle(prominent: true))
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onDisappear { clearSecret() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            clearSecret()
        }
        .confirmationDialog("Delete password for \(login.site)?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) {
                clearSecret()
                onDelete(login)
            }
        } message: {
            Text("This removes the saved login from Ikago on this Mac and can’t be undone. Apple Passwords isn’t affected.")
        }
    }

    private var metadataLine: String {
        let created = Date(timeIntervalSince1970: login.created).formatted(date: .abbreviated, time: .omitted)
        if let lastUsed = login.lastUsed {
            let used = Date(timeIntervalSince1970: lastUsed).formatted(date: .abbreviated, time: .omitted)
            return "Saved \(created) · Last used \(used)"
        }
        return "Saved \(created)"
    }

    private func detailRow<Content: View, Trailing: View>(
        label: String,
        @ViewBuilder content: () -> Content,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(colors.secondary)
                .frame(width: 72, alignment: .leading)
            content()
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func copyButton(field: String, help: String, action: @escaping () -> Void) -> some View {
        PasswordIconButton(
            symbol: copiedField == field ? "checkmark" : "doc.on.doc",
            help: copiedField == field ? "Copied" : help,
            tint: copiedField == field ? .green : .secondary,
            action: action
        )
    }

    private func toggleReveal() {
        if revealedPassword != nil {
            clearSecret()
            return
        }
        Task {
            do {
                let secret = try await PasswordVault.shared.password(for: login, reason: "reveal password for \(login.site)")
                revealedPassword = secret
                statusMessage = "Hides automatically after 30 seconds."
                hideTask?.cancel()
                hideTask = Task {
                    try? await Task.sleep(for: .seconds(30))
                    guard !Task.isCancelled else { return }
                    clearSecret()
                }
            } catch {
                if let description = (error as? LocalizedError)?.errorDescription { statusMessage = description }
            }
        }
    }

    private func copyPassword() {
        if let revealedPassword {
            PasswordClipboard.copySecret(revealedPassword)
            flashCopied("password", message: "Copied password. Clipboard clears automatically in 60 seconds.")
            return
        }
        Task {
            do {
                let secret = try await PasswordVault.shared.password(for: login, reason: "copy password for \(login.site)")
                PasswordClipboard.copySecret(secret)
                flashCopied("password", message: "Copied password. Clipboard clears automatically in 60 seconds.")
            } catch {
                if let description = (error as? LocalizedError)?.errorDescription { statusMessage = description }
            }
        }
    }

    private func beginEdit() {
        if let revealedPassword {
            let current = revealedPassword
            clearSecret()
            onEdit(login, current)
            return
        }
        Task {
            do {
                let secret = try await PasswordVault.shared.password(for: login, reason: "edit password for \(login.site)")
                onEdit(login, secret)
            } catch {
                if let description = (error as? LocalizedError)?.errorDescription { statusMessage = description }
            }
        }
    }

    private func flashCopied(_ field: String, message: String?) {
        copiedField = field
        if let message { statusMessage = message }
        copiedTask?.cancel()
        copiedTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            if copiedField == field { copiedField = nil }
        }
    }

    private func clearSecret() {
        hideTask?.cancel()
        hideTask = nil
        revealedPassword = nil
        if statusMessage == "Hides automatically after 30 seconds." { statusMessage = nil }
    }
}

/// Draft for adding a new password or editing an existing one.
struct LoginDraft: Identifiable {
    let id = UUID()
    let existing: PasswordVault.Login?
    var website: String
    var title: String
    var username: String
    var password: String

    init(existing: PasswordVault.Login? = nil, password: String = "") {
        self.existing = existing
        self.website = existing?.site ?? ""
        self.title = existing?.title ?? ""
        self.username = existing?.username ?? ""
        self.password = password
    }
}

/// Sheet for adding a new saved login or editing an existing one, with strong-password generation.
struct LoginEditorSheet: View {
    @State var draft: LoginDraft
    let colors: Palette
    let onSave: (LoginDraft) -> String?
    let onCancel: () -> Void

    @State private var showPassword = false
    @State private var error: String?

    private var normalizedSite: String {
        let trimmed = draft.website.trimmingCharacters(in: .whitespacesAndNewlines)
        return PasswordVault.site(URL(string: trimmed)?.host ?? trimmed)
    }

    private var valid: Bool { !normalizedSite.isEmpty && !draft.password.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft.existing == nil ? "Add Password" : "Edit Password")
                .font(.system(size: 15, weight: .semibold))
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    label("Website")
                    TextField("example.com", text: $draft.website).modalInput(colors)
                }
                GridRow {
                    label("Title")
                    TextField("Optional", text: $draft.title).modalInput(colors)
                }
                GridRow {
                    label("Username")
                    TextField("Email or username", text: $draft.username).modalInput(colors)
                }
                GridRow {
                    label("Password")
                    HStack(spacing: 6) {
                        Group {
                            if showPassword {
                                TextField("Password", text: $draft.password)
                                    .font(.system(size: 13, design: .monospaced))
                            } else {
                                SecureField("Password", text: $draft.password)
                                    .font(.system(size: 13))
                            }
                        }
                        .modalInput(colors)
                        PasswordIconButton(
                            symbol: showPassword ? "eye.slash" : "eye",
                            help: showPassword ? "Hide password" : "Show password"
                        ) { showPassword.toggle() }
                        Button("Generate") {
                            if let generated = PasswordGenerator.generate() {
                                draft.password = generated
                                showPassword = true
                            }
                        }
                        .buttonStyle(SettingsButtonStyle())
                        .help("Generate a strong password")
                    }
                }
            }
            if let error {
                Text(error).font(.system(size: 11.5)).foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Cancel") { draft.password = ""; onCancel() }
                    .buttonStyle(SettingsButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let message = onSave(draft) { error = message } else { draft.password = "" }
                }
                .buttonStyle(SettingsButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(!valid)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 460)
        .onDisappear { draft.password = "" }
    }

    private func label(_ title: String) -> some View {
        Text(title).font(.system(size: 12)).foregroundStyle(colors.secondary).gridColumnAlignment(.trailing)
    }
}
