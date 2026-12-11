import AppKit
import AuthenticationServices
import Foundation
import os

/// Hands saved logins straight to Apple Passwords (or another password manager) through macOS 26's native
/// Credential Exchange sheet (`ASCredentialExportManager`) — zero plain-text CSV files on disk, and Ikago knows
/// immediately when the handoff finishes so it can mark the logins exported on its own.
@MainActor
enum PasswordCredentialExchange {
    static let extensionName = "IkagoCredentialProvider.appex"
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "app.ikago.browser", category: "credential-exchange")

    /// Available whenever the build embeds the signed Credential Provider Extension (release / Ikago Test builds
    /// packaged with provisioning profiles). Ad hoc debug builds fall back to CSV export.
    static var isAvailable: Bool {
        guard let plugIns = Bundle.main.builtInPlugInsURL else { return false }
        return FileManager.default.fileExists(atPath: plugIns.appending(path: extensionName).path)
    }

    /// Retained across the out-of-process ViewBridge sheet lifecycle: macOS delivers deferred main-thread XPC
    /// invocations during and after sheet dismissal, so letting the manager deallocate as a local crashes in ViewBridge.
    private static var activeManager: ASCredentialExportManager?
    private static let pendingRunKey = "ikago.passwordExportInProgress"

    /// True when an earlier direct export was interrupted (e.g. a crash or quit mid-transfer) before completing.
    static var previousRunFailed: Bool {
        get { UserDefaults.standard.bool(forKey: pendingRunKey) }
        set {
            if newValue { UserDefaults.standard.set(true, forKey: pendingRunKey) }
            else { UserDefaults.standard.removeObject(forKey: pendingRunKey) }
        }
    }

    /// Presents macOS's Credential Exchange sheet on `window` and sends already-unlocked `plain` logins directly to
    /// the chosen password manager. Unlocking before `requestExport` ensures a cancelled Touch ID prompt never leaves
    /// an open export session inside `AuthenticationServicesAgent`.
    /// Returns `true` when exported, `false` when cancelled.
    static func export(_ plain: [(PasswordVault.Login, String)], window: NSWindow) async throws -> Bool {
        guard !plain.isEmpty else { return false }
        let storeState = await ASCredentialIdentityStore.shared.state()
        log.info("Starting credential export (\(plain.count) login(s)); storeEnabled=\(storeState.isEnabled, privacy: .public)")
        window.makeKeyAndOrderFront(nil)
        await Task.yield()
        let manager = ASCredentialExportManager(presentationAnchor: window)
        defer { activeManager = manager }
        previousRunFailed = true
        let options: ASCredentialExportManager.ExportOptions
        do {
            // Pass nil because Ikago bundles a single Credential Provider Extension.
            options = try await manager.requestExport(for: nil)
        } catch let error as NSError where error.domain == ASExtensionErrorDomain && error.code == ASExtensionError.userCanceled.rawValue {
            log.info("Credential export cancelled during requestExport")
            previousRunFailed = false
            return false
        } catch is CancellationError {
            previousRunFailed = false
            return false
        } catch {
            let ns = error as NSError
            log.error("requestExport failed: domain=\(ns.domain, privacy: .public) code=\(ns.code) desc=\(ns.localizedDescription, privacy: .public)")
            previousRunFailed = false
            throw error
        }
        let data = payload(for: plain, version: options.formatVersion)
        do {
            try await manager.exportCredentials(data)
            log.info("exportCredentials succeeded for \(plain.count) login(s)")
            previousRunFailed = false
            return true
        } catch let error as NSError where error.domain == ASExtensionErrorDomain && error.code == ASExtensionError.userCanceled.rawValue {
            log.info("Credential export cancelled during exportCredentials")
            previousRunFailed = false
            return false
        } catch is CancellationError {
            previousRunFailed = false
            return false
        } catch {
            let ns = error as NSError
            log.error("exportCredentials failed: domain=\(ns.domain, privacy: .public) code=\(ns.code) desc=\(ns.localizedDescription, privacy: .public)")
            previousRunFailed = false
            throw error
        }
    }

    /// Builds the `ASExportedCredentialData` payload for `plain`.
    static func payload(
        for plain: [(PasswordVault.Login, String)],
        version: ASExportedCredentialData.FormatVersion = .v1
    ) -> ASExportedCredentialData {
        let items: [ASImportableItem] = plain.map { login, password in
            let id = withUnsafeBytes(of: login.id.uuid) { Data($0) }
            let urls = [URL(string: "https://" + login.site)].compactMap { $0 }
            let basic = ASImportableCredential.BasicAuthentication(
                userName: login.username.isEmpty ? nil : .init(id: nil, fieldType: .string, value: login.username),
                password: .init(id: nil, fieldType: .concealedString, value: password)
            )
            return ASImportableItem(
                id: id,
                created: Date(timeIntervalSince1970: login.created),
                lastModified: Date(timeIntervalSince1970: login.lastUsed ?? login.created),
                title: login.title ?? login.site,
                scope: urls.isEmpty ? nil : ASImportableCredentialScope(urls: urls),
                credentials: [.basicAuthentication(basic)]
            )
        }
        let account = ASImportableAccount(
            id: Data("ikago".utf8),
            userName: "",
            email: "",
            collections: [],
            items: items
        )
        return ASExportedCredentialData(
            accounts: [account],
            formatVersion: version,
            exporterRelyingPartyIdentifier: "ikago.app",
            exporterDisplayName: "Ikago",
            timestamp: Date()
        )
    }
}
