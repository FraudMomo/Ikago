import AppKit
import Foundation

/// The file of passwords waiting for Apple Passwords to import it, erased without the person asking: as soon as they
/// come back to Ikago after Passwords has read it (the logins then count as exported), after ten minutes whatever
/// happened, and when Ikago quits. It lives here, not in Settings, so leaving the page never leaves the file behind.
@MainActor
@Observable
final class PasswordExportHandoff {
    static let shared = PasswordExportHandoff()

    /// The file waiting to be imported.
    private(set) var file: URL?
    /// What happened to the last file, for Settings to show.
    private(set) var outcome: String?

    @ObservationIgnored private var logins: Set<UUID> = []
    /// When the file was last read as it was written: a later time means something (Passwords) read it since.
    @ObservationIgnored private var writtenAccess: timespec?
    @ObservationIgnored private var returning: NSObjectProtocol?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    private static let wait: Duration = .seconds(10 * 60)

    /// Watches `url`, just written with `logins`, until it is imported or its time is up.
    func hand(_ url: URL, logins: Set<UUID>) {
        if file != nil { finish(force: true) }
        file = url
        self.logins = logins
        writtenAccess = Self.accessTime(url)
        outcome = nil
        returning = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PasswordExportHandoff.shared.finish(force: false) }
        }
        deadline = Task { [weak self] in
            try? await Task.sleep(for: Self.wait)
            guard !Task.isCancelled else { return }
            self?.finish(force: true)
        }
    }

    /// Erases the file now and counts nothing as exported.
    func cancel() {
        guard file != nil else { return }
        logins = []
        finish(force: true, cancelled: true)
    }

    /// Erases the file once it has been read (or now, with `force`), counting its logins as exported if it was read.
    func finish(force: Bool, cancelled: Bool = false) {
        guard let url = file else { return }
        let read = !cancelled && wasRead(url)
        guard read || force else { return }
        if read { try? PasswordVault.shared.markExported(logins) }
        do {
            try PasswordImport.erase(url)
            outcome = cancelled ? "Cancelled. The file was erased."
                : read ? "Exported. Ikago erased the file." : "Not imported in time, so Ikago erased the file."
        } catch {
            outcome = FileManager.default.fileExists(atPath: url.path)
                ? "The file couldn’t be erased; delete “\(url.lastPathComponent)” yourself." : nil
        }
        stop()
    }

    private func stop() {
        if let returning { NotificationCenter.default.removeObserver(returning) }
        returning = nil
        deadline?.cancel()
        deadline = nil
        file = nil
        logins = []
        writtenAccess = nil
    }

    private func wasRead(_ url: URL) -> Bool {
        guard let before = writtenAccess, let now = Self.accessTime(url) else { return false }
        return (now.tv_sec, now.tv_nsec) > (before.tv_sec, before.tv_nsec)
    }

    /// The file's last access time: reading a file moves it on.
    private static func accessTime(_ url: URL) -> timespec? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return info.st_atimespec
    }
}
