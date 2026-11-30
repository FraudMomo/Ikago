#if DEBUG
import Foundation

/// The blue dots for passwords waiting for Apple Passwords (the category and its Saved tab) and Ignore This Time: ignoring
/// hides the dots for what waits, a new or changed login brings them back, and Export and Choose still list everything.
@MainActor
enum PasswordExportAttentionChecks {
    static func run() async {
        guard WebProfiles.isTestMode else { return }
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST passwordexport \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let vault = PasswordVault.shared
        defer { try? vault.deleteAll() }
        try? vault.deleteAll()
        func save(_ site: String, _ user: String, _ password: String) {
            do { try vault.add([.init(url: "https://\(site)", title: nil, username: user, password: password, savedHere: true)]) }
            catch { print("IKTEST passwordexport add failed: \(error)") }
        }
        func dots() -> (category: Bool, saved: Bool, autofill: Bool) {
            (SettingsBadges.shows(.passwords), SettingsBadges.shows(.passwords, page: "Saved"), SettingsBadges.shows(.passwords, page: "AutoFill"))
        }

        check(dots() == (false, false, false), "no dots without waiting passwords")
        save("one.test", "ana", "first secret 1")
        save("two.test", "bo", "second secret 2")
        check(dots() == (true, true, false), "waiting passwords raise the category's dot and the Saved tab's, not AutoFill's")

        try? vault.ignoreUnexported()
        check(dots() == (false, false, false), "Ignore This Time clears both dots")
        check(vault.unexported.count == 2 && vault.awaitingExport.isEmpty, "the ignored passwords still wait for export")

        save("three.test", "cy", "third secret 3")
        check(dots() == (true, true, false) && vault.awaitingExport.count == 1, "a new login brings the dots back, for it alone")
        save("one.test", "ana", "first secret 1")
        check(vault.awaitingExport.count == 1, "saving the same password again changes nothing")
        save("one.test", "ana", "first secret, changed")
        check(dots().saved && vault.awaitingExport.count == 2 && vault.unexported.count == 3, "a changed password is new again")

        try? vault.ignoreUnexported()
        check(dots() == (false, false, false) && vault.unexported.count == 3, "ignoring again sets the new ones aside too")

        let reopened = PasswordVault(directory: SessionStore.standard.directory, usesTestKey: true)
        check(reopened.unexported.count == 3 && reopened.awaitingExport.isEmpty, "the choice is saved with the vault")
        let plain = try? await vault.passwords(for: vault.unexported, reason: "check")
        check(plain?.count == 3, "Export All still has the ignored passwords")

        try? vault.markExported(Set(vault.unexported.map(\.id)))
        check(vault.unexported.isEmpty && dots() == (false, false, false), "exporting them clears the list")
        save("four.test", "di", "fourth secret 4")
        check(dots().saved, "a later new login shows the dots")
        print("IKTEST passwordexportchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
