import AppKit
import SwiftUI

/// Settings ▸ Passwords ▸ Saved: hands Apple Passwords the logins saved in Ikago that it doesn't have yet. Apple offers
/// no API for adding passwords, so this writes the Passwords app's own import format to a file the person imports
/// (File ▸ Import Passwords…); `PasswordExportHandoff` holds the file until the person confirms import (or cancels,
/// after ten minutes, or at quit) so leaving Settings never strands a plain-text copy. Export All takes the logins saved here and never exported (or changed
/// since), so nothing is handed over twice; Choose… picks any of them, including imported or already exported ones.
/// Ignore This Time (in the row's menu) sets the waiting ones aside so the blue dots go until a new or changed login
/// is saved; they stay listed for Export All and Choose.
struct PasswordExportSection: View {
    @State private var status: String?
    @State private var exporting = false
    private var vault: PasswordVault { .shared }
    private var handoff: PasswordExportHandoff { .shared }

    var body: some View {
        let count = vault.unexported.count, waiting = vault.awaitingExport.count, total = vault.logins.count
        let direct = PasswordCredentialExchange.isAvailable
        let footer = direct
            ? "Sends passwords directly to Apple Passwords without writing a file. Apple Passwords skips duplicates automatically."
            : "Passwords saved in Ikago aren’t in Apple Passwords until you export them. Apple Passwords skips duplicates if you export everything again."
        let rowTitle = total == 0 ? "No passwords to export"
            : count == 0 ? "All caught up"
            : "\(count) password\(count == 1 ? "" : "s") only in Ikago"
        let defaultSubtitle = total == 0 ? "Passwords you save in Ikago can be exported to Apple Passwords here"
            : count == 0 ? "You can still export all \(total) to catch any missed ones—Apple Passwords skips duplicates"
            : waiting == 0 ? "Ignored for now. A new password brings the dot back."
            : "Saved in Ikago and not yet in Apple Passwords"
        PageSection(title: "Export to Apple Passwords", footer: footer) {
            if let file = handoff.file {
                VStack(alignment: .leading, spacing: 10) {
                    Text("In Passwords, choose File ▸ Import Passwords… and pick “\(file.lastPathComponent)”. Then come back here to erase it, because it holds the passwords in plain text.")
                        .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button("Open Passwords") { openPasswordsApp() }.buttonStyle(SettingsButtonStyle())
                        Spacer()
                        Button("Cancel") { handoff.cancel() }.buttonStyle(SettingsButtonStyle())
                        Button("Imported, Erase File") { handoff.complete() }
                            .buttonStyle(SettingsButtonStyle(prominent: true))
                    }
                }
                .padding(.vertical, 12)
            } else {
                PageRow(title: rowTitle, subtitle: status ?? handoff.outcome ?? defaultSubtitle) {
                    HStack(spacing: 8) {
                        // The dot is the one on the Saved tab and the category: Ignore This Time clears all three.
                        if waiting > 0 { Circle().fill(Color.settingsAccent).frame(width: 7, height: 7).accessibilityHidden(true) }
                        Button("Choose…") { choosing = true }.buttonStyle(SettingsButtonStyle()).disabled(total == 0 || exporting)
                        if count > 0 {
                            Button("Export New…") { Task { await export(vault.unexported) } }
                                .buttonStyle(SettingsButtonStyle(prominent: true)).disabled(exporting)
                        } else {
                            Button("Export All…") { Task { await export(vault.logins) } }
                                .buttonStyle(SettingsButtonStyle(prominent: total > 0)).disabled(total == 0 || exporting)
                        }
                        if waiting > 0 || (count > 0 && total > count) || (direct && total > 0) {
                            Menu {
                                if count > 0 && total > count {
                                    Button("Export All \(total) Passwords…") { Task { await export(vault.logins) } }
                                }
                                if waiting > 0 { Button("Ignore This Time") { ignoreThisTime() } }
                                if direct && total > 0 {
                                    if (count > 0 && total > count) || waiting > 0 { Divider() }
                                    Button("Export as CSV…") { Task { await exportCSV(vault.unexported.isEmpty ? vault.logins : vault.unexported) } }
                                }
                            } label: {
                                Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).frame(width: 22, height: 24)
                            }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                            .help("More")
                        }
                    }
                }
                PageDivider()
                PageRow(title: "Remind me to export", subtitle: "Once a week while some passwords are only in Ikago") {
                    Toggle("Remind me to export", isOn: Binding(get: { PasswordExportReminder.shared.enabled },
                                                               set: { PasswordExportReminder.shared.enabled = $0 }))
                        .labelsHidden().toggleStyle(.switch)
                }
            }
        }
        .onAppear {
            if !exporting && PasswordCredentialExchange.previousRunFailed {
                PasswordCredentialExchange.previousRunFailed = false
                status = "The previous export didn’t finish. Try exporting again."
            }
        }
        .sheet(isPresented: $choosing, onDismiss: {
            let pending = chosenForExport
            chosenForExport = []
            if !pending.isEmpty { Task { await export(pending) } }
        }) {
            PasswordExportChooser { chosen in
                chosenForExport = chosen
                choosing = false
            }
        }
    }

    @State private var choosing = false
    @State private var chosenForExport: [PasswordVault.Login] = []

    private func export(_ logins: [PasswordVault.Login]) async {
        guard !logins.isEmpty else { return }
        if PasswordCredentialExchange.isAvailable, let raw = NSApp.keyWindow ?? NSApp.mainWindow {
            let window = raw.sheetParent ?? raw
            await exportDirect(logins, window: window)
        } else {
            await exportCSV(logins)
        }
    }

    private func exportDirect(_ logins: [PasswordVault.Login], window: NSWindow) async {
        guard !exporting else { return }
        exporting = true
        defer { exporting = false }
        let plain: [(PasswordVault.Login, String)]
        do {
            plain = try await vault.passwords(for: logins, reason: "export \(logins.count) password\(logins.count == 1 ? "" : "s") to Apple Passwords")
        } catch {
            if let description = (error as? LocalizedError)?.errorDescription { status = "Not exported: \(description)" }
            return
        }
        do {
            let exported = try await PasswordCredentialExchange.export(plain, window: window)
            guard exported else { return }
            try? vault.markExported(Set(logins.map(\.id)))
            status = "Exported \(logins.count) password\(logins.count == 1 ? "" : "s") to Apple Passwords."
        } catch {
            status = (error as? LocalizedError)?.errorDescription.map { "Not exported: \($0)" }
                ?? "Not exported: \(error.localizedDescription)"
        }
    }

    private func exportCSV(_ logins: [PasswordVault.Login]) async {
        guard !logins.isEmpty else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Ikago Passwords.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.message = "Save the passwords for Apple Passwords. Ikago erases the file once you’ve imported it."
        panel.prompt = "Export"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let plain = try await vault.passwords(for: logins, reason: "export \(logins.count) password\(logins.count == 1 ? "" : "s") for Apple Passwords")
            var csv = "Title,URL,Username,Password,Notes,OTPAuth\n"
            for (login, password) in plain {
                csv += [login.title ?? login.site, "https://" + login.site, login.username, password, "", ""].map(Self.field).joined(separator: ",") + "\n"
            }
            try? FileManager.default.removeItem(at: url)
            guard FileManager.default.createFile(atPath: url.path, contents: Data(csv.utf8), attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            handoff.hand(url, logins: Set(logins.map(\.id)))
            status = nil
            openPasswordsApp()
        } catch {
            status = (error as? LocalizedError)?.errorDescription.map { "Not exported: \($0)" } ?? status
        }
    }

    /// Sets the waiting passwords aside: no dots until a new or changed one comes, and the weekly reminder waits too.
    private func ignoreThisTime() {
        do {
            try vault.ignoreUnexported()
            PasswordExportReminder.shared.notNow()
            status = nil
        } catch {
            status = (error as? LocalizedError)?.errorDescription.map { "Not ignored: \($0)" } ?? status
        }
    }

    /// RFC 4180: always quoted, quotes doubled.
    private static func field(_ value: String) -> String { "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

    private func openPasswordsApp() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Passwords") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }
}

/// Choose which saved logins go to Apple Passwords: the ones only in Ikago are ticked; Show all lists every login.
private struct PasswordExportChooser: View {
    let done: ([PasswordVault.Login]) -> Void
    @State private var selected: Set<UUID> = Set(PasswordVault.shared.unexported.map(\.id))
    @State private var showAll = PasswordVault.shared.unexported.isEmpty
    @State private var query = ""

    var body: some View {
        let vault = PasswordVault.shared
        let pending = Set(vault.unexported.map(\.id))
        let rows = (showAll ? vault.logins : vault.logins.filter { pending.contains($0.id) })
            .filter { query.isEmpty || $0.site.localizedCaseInsensitiveContains(query) || $0.username.localizedCaseInsensitiveContains(query) }
            .sorted { $0.site < $1.site }
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Choose Passwords to Export").font(.system(size: 15, weight: .semibold))
                Text("Apple Passwords skips passwords it already has.").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            HStack {
                TextField("Search", text: $query).textFieldStyle(.roundedBorder)
                Toggle("Show all passwords", isOn: $showAll).toggleStyle(.checkbox)
            }
            List(rows) { login in
                Toggle(isOn: Binding(get: { selected.contains(login.id) },
                                     set: { on in if on { selected.insert(login.id) } else { selected.remove(login.id) } })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(login.title ?? login.site).lineLimit(1)
                        Text(login.username + (pending.contains(login.id) ? " · only in Ikago" : ""))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .toggleStyle(.checkbox)
            }
            .frame(minHeight: 250)
            HStack {
                let allSelected = !rows.isEmpty && rows.allSatisfy { selected.contains($0.id) }
                Button(allSelected ? "Select None" : "Select All") {
                    if allSelected { selected.subtract(rows.map(\.id)) }
                    else { selected.formUnion(rows.map(\.id)) }
                }
                .buttonStyle(SettingsButtonStyle())
                .disabled(rows.isEmpty)
                Spacer()
                Button("Cancel") { done([]) }.buttonStyle(SettingsButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Export \(selected.count)…") { done(vault.logins.filter { selected.contains($0.id) }) }
                    .buttonStyle(SettingsButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction).disabled(selected.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 460, height: 440)
    }
}
