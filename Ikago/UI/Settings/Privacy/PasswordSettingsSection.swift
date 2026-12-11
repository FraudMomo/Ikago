import AppKit
import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers

/// Settings ▸ Passwords: where logins come from, managing Ikago's vault (view, reveal, copy, add, edit, delete), and
/// importing/exporting with Apple Passwords.
struct PasswordSettingsSection: View {
    @Bindable var state: BrowserState
    @State private var vault = PasswordVault.shared
    @State private var status: String?
    @State private var vaultError: String?
    @State private var confirmingDeleteAll = false
    @State private var pendingDelete: PasswordVault.Login?
    @State private var selectedLogin: PasswordVault.Login?
    @State private var editingDraft: LoginDraft?
    @State private var filter = ""
    /// Sites and usernames stay hidden until Touch ID or the Mac password.
    @State private var unlocked = false
    @State private var lockTask: Task<Void, Never>?

    private var webKit: Bool { BrowserRuntime.runs(.webkit) }
    private var source: PasswordSource { PasswordSource.current }

    var body: some View {
        PageSection(title: "AutoFill", footer: footer) {
            PageRow(title: "Fill passwords", subtitle: "Show a key in sign-in fields") {
                Toggle("Fill passwords", isOn: Binding(get: { state.browserPreferences.passwordAutoFill ?? true },
                                                       set: { state.browserPreferences.passwordAutoFill = $0 }))
                    .labelsHidden().toggleStyle(.switch)
            }
            if source == .ikago && state.browserPreferences.passwordAutoFill ?? true {
                PageDivider()
                PageRow(title: "Offer to save passwords", subtitle: "After you sign in, save new logins and update changed ones") {
                    Toggle("Offer to save passwords", isOn: Binding(get: { state.browserPreferences.passwordOfferSave ?? true },
                                                                    set: { state.browserPreferences.passwordOfferSave = $0 }))
                        .labelsHidden().toggleStyle(.switch)
                }
                if let never = state.browserPreferences.passwordNeverSave, !never.isEmpty {
                    PageDivider()
                    PageRow(title: "Never saved for", subtitle: never.sorted().joined(separator: ", ")) {
                        Button("Clear") { state.browserPreferences.passwordNeverSave = nil }
                            .buttonStyle(SettingsButtonStyle())
                    }
                }
                PageDivider()
                PageRow(title: "Suggest strong passwords", subtitle: "When you sign up or change a password, offer a new one and save it") {
                    Toggle("Suggest strong passwords", isOn: Binding(get: { state.browserPreferences.passwordSuggestStrong ?? true },
                                                                     set: { state.browserPreferences.passwordSuggestStrong = $0 }))
                        .labelsHidden().toggleStyle(.switch)
                }
                PageDivider()
                PageRow(title: "Suggest logins automatically", subtitle: "Show saved logins when you click a sign-in field. Off: click the key first") {
                    Toggle("Suggest logins automatically", isOn: Binding(get: { state.browserPreferences.passwordSuggestOnFocus ?? true },
                                                                         set: { state.browserPreferences.passwordSuggestOnFocus = $0 }))
                        .labelsHidden().toggleStyle(.switch)
                }
            }
            if webKit {
                PageDivider()
                PageRow(title: "Fill from", subtitle: "Chromium always uses Ikago Passwords") {
                    SettingsMenu(selection: Binding(get: { source },
                                                    set: { state.browserPreferences.passwordSource = $0.rawValue }),
                                 options: [(PasswordSource.ikago, "Ikago Passwords"), (PasswordSource.apple, "Apple Passwords")])
                }
            }
        }
        PageSection(title: "Saved in Ikago", footer: "Encrypted on this Mac. Revealing, copying, or filling a password requires Touch ID or your Mac password.") {
            if let issue = vault.loadIssue {
                Text(issue).font(.system(size: 13)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
            } else if vault.logins.isEmpty {
                PageRow(title: "No saved passwords", subtitle: "Add one, import from Apple Passwords, or save one when you sign in") {
                    Button("Add…") { editingDraft = LoginDraft() }.buttonStyle(SettingsButtonStyle())
                }
            } else if !unlocked {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                            .fill(Color.settingsAccent.opacity(0.14))
                        Image(systemName: "lock.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.settingsAccent)
                    }
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(vault.logins.count) saved password\(vault.logins.count == 1 ? "" : "s")")
                            .font(.system(size: 13, weight: .medium))
                        Text("Unlock with Touch ID or your Mac password to view, copy, or edit")
                            .font(.system(size: 11.5)).foregroundStyle(state.palette.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Add…") { editingDraft = LoginDraft() }.buttonStyle(SettingsButtonStyle())
                    Button("Unlock…") { unlock() }.buttonStyle(SettingsButtonStyle(prominent: true))
                }
                .padding(.vertical, 10)
            } else {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12))
                            .foregroundStyle(state.palette.secondary)
                        TextField("Search \(vault.logins.count) password\(vault.logins.count == 1 ? "" : "s")", text: $filter)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                        if !filter.isEmpty {
                            Button { filter = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(state.palette.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Clear search")
                        }
                    }
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .fill(Color.primary.opacity(state.palette.isDark ? 0.08 : 0.045)))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .strokeBorder(Color.primary.opacity(state.palette.isDark ? 0.14 : 0.08), lineWidth: 0.75))
                    Button("Add…") { editingDraft = LoginDraft() }
                        .buttonStyle(SettingsButtonStyle())
                        .help("Add a new password")
                    Button { lock() } label: { Label("Lock", systemImage: "lock") }
                        .buttonStyle(SettingsButtonStyle())
                        .help("Lock saved passwords")
                }
                .padding(.vertical, 10)

                if matching.isEmpty {
                    PageDivider()
                    Text("No passwords match “\(filter.trimmingCharacters(in: .whitespaces))”.")
                        .font(.system(size: 12.5)).foregroundStyle(state.palette.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 18)
                } else {
                    ForEach(shown) { login in
                        PageDivider()
                        LoginRow(
                            login: login,
                            colors: state.palette,
                            onSelect: { selectedLogin = login },
                            onCopyUsername: { PasswordClipboard.copyPlain(login.username) },
                            onCopyPassword: { await copyPassword(for: login) },
                            onEdit: { beginEdit(for: login) },
                            onDelete: { pendingDelete = login }
                        )
                    }
                    if matching.count > Self.listLimit {
                        PageDivider()
                        Text("Showing \(Self.listLimit) of \(matching.count). Search to find the others.")
                            .font(.system(size: 11)).foregroundStyle(state.palette.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10)
                    }
                }

                if let vaultError {
                    PageDivider()
                    Text(vaultError).font(.system(size: 11.5)).foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                }

                PageDivider()
                HStack {
                    Text(filter.trimmingCharacters(in: .whitespaces).isEmpty
                         ? "\(vault.logins.count) password\(vault.logins.count == 1 ? "" : "s")"
                         : "\(matching.count) of \(vault.logins.count) matching")
                        .font(.system(size: 11.5)).foregroundStyle(state.palette.secondary)
                    Spacer()
                    Button("Delete All…", role: .destructive) { confirmingDeleteAll = true }
                        .buttonStyle(SettingsButtonStyle())
                }
                .padding(.vertical, 8)
            }
        }
        .onAppear { vault.loadIfNeeded(force: true) }  // opening Settings retries a vault that failed to open
        .onDisappear { lock() }
        .sheet(item: $selectedLogin) { login in
            if let current = vault.logins.first(where: { $0.id == login.id }) {
                LoginDetailSheet(
                    login: current,
                    colors: state.palette,
                    onEdit: { target, secret in
                        selectedLogin = nil
                        editingDraft = LoginDraft(existing: target, password: secret)
                    },
                    onDelete: { target in
                        selectedLogin = nil
                        remove([target.id])
                    },
                    onDismiss: { selectedLogin = nil }
                )
            }
        }
        .sheet(item: $editingDraft) { draft in
            LoginEditorSheet(
                draft: draft,
                colors: state.palette,
                onSave: { edited in saveDraft(edited) },
                onCancel: { editingDraft = nil }
            )
        }
        .confirmationDialog("Delete password for \(pendingDelete?.site ?? "")?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let target = pendingDelete { remove([target.id]) }
                pendingDelete = nil
            }
        } message: {
            Text("This removes the saved login from Ikago on this Mac and can’t be undone. Apple Passwords isn’t affected.")
        }
        .confirmationDialog("Delete all \(vault.logins.count) passwords saved in Ikago?", isPresented: $confirmingDeleteAll) {
            Button("Delete All", role: .destructive) { deleteAll() }
        } message: {
            Text("They’re removed from this Mac and can’t be recovered. Apple Passwords isn’t affected.")
        }

        PasswordExportSection()

        PageSection(title: "Import from Apple Passwords",
                    footer: "In the Passwords app, choose File ▸ Export All Passwords…, then import the file here. Ikago offers to erase it afterwards.") {
            PageRow(title: "Passwords app", subtitle: "Export your passwords to a file first") {
                Button("Open Passwords") { openPasswordsApp() }.buttonStyle(SettingsButtonStyle())
            }
            PageDivider()
            PageRow(title: "Exported file", subtitle: status ?? "A .csv file from Apple Passwords or Chrome") {
                Button("Import…") { importFile() }.buttonStyle(SettingsButtonStyle(prominent: true))
            }
        }
    }

    private var footer: String {
        if source == .apple {
            return "The key opens Apple Passwords, where you confirm with Touch ID and choose a login; Apple types it into the page, and Ikago never sees it."
        }
        return "The key lists your saved logins for the site. Pick one and confirm with Touch ID; Ikago fills it into that page only."
    }

    private static let listLimit = 200

    private var matching: [PasswordVault.Login] {
        let query = filter.trimmingCharacters(in: .whitespaces).lowercased()
        let sorted = vault.logins.sorted { ($0.title ?? $0.site, $0.site, $0.username) < ($1.title ?? $1.site, $1.site, $1.username) }
        return query.isEmpty ? sorted : sorted.filter {
            $0.site.contains(query)
                || $0.username.lowercased().contains(query)
                || ($0.title?.lowercased().contains(query) ?? false)
        }
    }

    private var shown: [PasswordVault.Login] { Array(matching.prefix(Self.listLimit)) }

    private func openPasswordsApp() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Passwords") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.message = "Choose the file you exported from the Passwords app. Ikago offers to erase it after importing."
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let result = try PasswordImport.parse(String(contentsOf: url, encoding: .utf8))
            let count = try vault.add(result.logins)
            if !webKit || state.browserPreferences.passwordSource == nil { state.browserPreferences.passwordSource = PasswordSource.ikago.rawValue }
            var message = "Imported \(count) password\(count == 1 ? "" : "s")"
            if result.skipped > 0 { message += ", skipped \(result.skipped) without a website" }
            if confirmErase(count: count, skipped: result.skipped) {
                do { try PasswordImport.erase(url); message += ". The exported file was erased." } catch {
                    message += ". The exported file couldn’t be erased; delete it yourself."
                }
            } else { message += ". The exported file was kept; delete it when you’re done, because it holds your passwords in plain text." }
            status = message
        } catch {
            status = "Nothing was imported: \(error.localizedDescription)"
        }
    }

    /// The export is the person's only plain-text copy of anything Ikago skipped, so erasing is their call.
    private func confirmErase(count: Int, skipped: Int) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Imported \(count) password\(count == 1 ? "" : "s"). Erase the exported file?"
        var text = "It holds your passwords in plain text, so any app you run could read it."
        if skipped > 0 {
            text += " \(skipped) entr\(skipped == 1 ? "y" : "ies") without a website, such as notes or Wi-Fi networks, weren’t imported and would be erased with it. They stay in the app you exported from."
        }
        alert.informativeText = text
        alert.addButton(withTitle: "Erase File")
        alert.addButton(withTitle: "Keep File")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func unlock() {
        let context = LAContext()
        Task { @MainActor in
            defer { context.invalidate() }
            if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "view your saved passwords")) == true {
                unlocked = true
                vaultError = nil
                scheduleAutoLock()
            }
        }
    }

    private func lock() {
        lockTask?.cancel()
        lockTask = nil
        unlocked = false
        filter = ""
        selectedLogin = nil
        editingDraft = nil
        pendingDelete = nil
        vaultError = nil
    }

    private func scheduleAutoLock() {
        lockTask?.cancel()
        lockTask = Task {
            try? await Task.sleep(for: .seconds(5 * 60))
            guard !Task.isCancelled else { return }
            lock()
        }
    }

    private func copyPassword(for login: PasswordVault.Login) async -> Bool {
        do {
            let secret = try await vault.password(for: login, reason: "copy password for \(login.site)")
            PasswordClipboard.copySecret(secret)
            vaultError = nil
            return true
        } catch {
            if let description = (error as? LocalizedError)?.errorDescription { vaultError = description }
            return false
        }
    }

    private func beginEdit(for login: PasswordVault.Login) {
        Task {
            do {
                let secret = try await vault.password(for: login, reason: "edit password for \(login.site)")
                vaultError = nil
                editingDraft = LoginDraft(existing: login, password: secret)
            } catch {
                if let description = (error as? LocalizedError)?.errorDescription { vaultError = description }
            }
        }
    }

    private func saveDraft(_ draft: LoginDraft) -> String? {
        let website = draft.website.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = draft.username.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let existing = draft.existing {
                try vault.update(existing.id, url: website, title: title.isEmpty ? nil : title, username: username, password: draft.password)
            } else {
                try vault.add([.init(url: website, title: title.isEmpty ? nil : title, username: username, password: draft.password, savedHere: true)])
            }
            editingDraft = nil
            vaultError = nil
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? "That password couldn’t be saved."
        }
    }

    private func remove(_ ids: Set<UUID>) {
        do { try vault.delete(ids); vaultError = nil } catch { vaultError = error.localizedDescription }
    }

    private func deleteAll() {
        do { try vault.deleteAll(); lock() } catch { vaultError = error.localizedDescription }
    }
}

private struct LoginRow: View {
    let login: PasswordVault.Login
    let colors: Palette
    let onSelect: () -> Void
    let onCopyUsername: () -> Void
    let onCopyPassword: () async -> Bool
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var hovering = false
    @State private var copiedPassword = false
    @State private var copiedTask: Task<Void, Never>?

    private var unexported: Bool { login.savedHere == true && login.exported == nil }
    private var primaryTitle: String { login.title?.isEmpty == false ? login.title! : login.site }
    private var subtitle: String {
        let user = login.username.isEmpty ? "No username" : login.username
        if let title = login.title, !title.isEmpty, title.caseInsensitiveCompare(login.site) != .orderedSame {
            return "\(user) · \(login.site)"
        }
        return user
    }

    var body: some View {
        HStack(spacing: 10) {
            SiteMonogram(site: login.site, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(primaryTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(colors.text)
                        .lineLimit(1)
                    if unexported {
                        Text("Only in Ikago")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.settingsAccent)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.settingsAccent.opacity(0.12)))
                    }
                }
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(colors.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if hovering || copiedPassword {
                PasswordIconButton(
                    symbol: copiedPassword ? "checkmark" : "key",
                    help: copiedPassword ? "Copied password" : "Copy password",
                    tint: copiedPassword ? .green : .secondary
                ) {
                    Task {
                        guard await onCopyPassword() else { return }
                        copiedPassword = true
                        copiedTask?.cancel()
                        copiedTask = Task {
                            try? await Task.sleep(for: .seconds(2))
                            guard !Task.isCancelled else { return }
                            copiedPassword = false
                        }
                    }
                }
                Menu {
                    MenuButton("View Details…", MenuSymbol.show, action: onSelect)
                    if !login.username.isEmpty { MenuButton("Copy Username", MenuSymbol.copy, action: onCopyUsername) }
                    MenuButton("Copy Password", MenuSymbol.copy) { Task { _ = await onCopyPassword() } }
                    MenuButton("Edit…", MenuSymbol.rename, action: onEdit)
                    Divider()
                    MenuButton("Delete…", MenuSymbol.delete, role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(colors.secondary)
                        .frame(width: 26, height: 26)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("More actions")
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(colors.secondary.opacity(hovering ? 0.8 : 0.45))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            .fill(Color.primary.opacity(hovering ? 0.045 : 0)))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hovering = $0 }
        .contextMenu {
            MenuButton("View Details…", MenuSymbol.show, action: onSelect)
            if !login.username.isEmpty { MenuButton("Copy Username", MenuSymbol.copy, action: onCopyUsername) }
            MenuButton("Copy Password", MenuSymbol.copy) { Task { _ = await onCopyPassword() } }
            MenuButton("Edit…", MenuSymbol.rename, action: onEdit)
            Divider()
            MenuButton("Delete…", MenuSymbol.delete, role: .destructive, action: onDelete)
        }
    }
}
