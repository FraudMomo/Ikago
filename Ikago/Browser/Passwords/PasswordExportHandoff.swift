import Foundation

/// The file of passwords waiting for Apple Passwords to import it, owned here rather than in Settings so leaving the
/// page never leaves a plain-text copy behind. Erased when the person confirms they imported it (`complete`), on
/// `cancel`, after ten minutes (`expire`), or when Ikago quits. Never guesses from file access time: Spotlight, Finder,
/// QuickLook and iCloud Drive read newly saved files on their own, which erased the file before Passwords could import it.
@MainActor
@Observable
final class PasswordExportHandoff {
    static let shared = PasswordExportHandoff()

    /// The file waiting to be imported.
    private(set) var file: URL?
    /// What happened to the last file, for Settings to show.
    private(set) var outcome: String?

    @ObservationIgnored private var logins: Set<UUID> = []
    @ObservationIgnored private var deadline: Task<Void, Never>?
    private static let wait: Duration = .seconds(10 * 60)

    /// Watches `url`, just written with `logins`, until the person confirms import, cancels, or its time is up.
    func hand(_ url: URL, logins: Set<UUID>) {
        if file != nil { expire() }
        file = url
        self.logins = logins
        outcome = nil
        deadline = Task { [weak self] in
            try? await Task.sleep(for: Self.wait)
            guard !Task.isCancelled else { return }
            self?.expire()
        }
    }

    /// Marks the logins as exported and erases the plain-text file.
    func complete() {
        finish(imported: true, erasedMessage: "Exported. Ikago erased the file.")
    }

    /// Erases the file now and counts nothing as exported.
    func cancel() {
        finish(imported: false, erasedMessage: "Cancelled. The file was erased.")
    }

    /// Erases an abandoned file (timeout or app quit) without counting its logins as exported.
    func expire() {
        finish(imported: false, erasedMessage: "Not imported in time, so Ikago erased the file.")
    }

    private func finish(imported: Bool, erasedMessage: String) {
        guard let url = file else { return }
        if imported { try? PasswordVault.shared.markExported(logins) }
        do {
            try PasswordImport.erase(url)
            outcome = erasedMessage
        } catch {
            outcome = FileManager.default.fileExists(atPath: url.path)
                ? "The file couldn’t be erased; delete “\(url.lastPathComponent)” yourself."
                : (imported ? "Exported." : nil)
        }
        stop()
    }

    private func stop() {
        deadline?.cancel()
        deadline = nil
        file = nil
        logins = []
    }
}
