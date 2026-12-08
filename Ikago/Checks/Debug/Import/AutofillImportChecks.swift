#if DEBUG
import Foundation

/// Addresses and cards from other browsers: Chromium's current and older `Web Data` tables, its cards opened with the
/// Safe Storage key (and skipped without it), Firefox's `autofill-profiles.json`, values from outside checked, and a
/// second import adding nothing.
@MainActor
enum AutofillImportChecks {
    static func run() async {
        guard WebProfiles.isTestMode else { return }
        var failures = 0
        func check(_ value: Bool, _ name: String) {
            print("IKTEST autofillimport \(value ? "PASS" : "FAIL") \(name)")
            if !value { failures += 1 }
        }
        let root = FileManager.default.temporaryDirectory.appending(path: "IkagoAutofillImport-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root); try? PasswordVault.shared.deleteAll() }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            // The same independent vector as the cookie check: the key from "ikago-test", a test card number sealed
            // with AES-128-CBC by OpenSSL; the second card opens to digits that fail the Luhn check.
            let key = try ChromiumCookieCrypto.derive(password: Data("ikago-test".utf8))
            let current = root.appending(path: "Current")
            try BrowserImportChecks.database(current, sql: """
                CREATE TABLE addresses(guid TEXT, use_count INTEGER); CREATE TABLE address_type_tokens(guid TEXT, type INTEGER, value TEXT);
                INSERT INTO addresses VALUES('a', 1);
                INSERT INTO address_type_tokens VALUES('a', 7, 'Ada Lovelace'), ('a', 60, 'Engines Ltd'), ('a', 77, '12 Example Street
                Flat 3'), ('a', 33, 'London'), ('a', 35, 'N1 1AA'), ('a', 36, 'GB'), ('a', 9, 'ada@example.com'), ('a', 999, 'ignored');
                INSERT INTO address_type_tokens VALUES('orphan', 7, 'No address row');
                CREATE TABLE credit_cards(guid TEXT, name_on_card TEXT, expiration_month INTEGER, expiration_year INTEGER, card_number_encrypted BLOB, nickname TEXT);
                INSERT INTO credit_cards VALUES('c1', 'Ada Lovelace', 4, 2031, X'76313055408d30ddf1792c03bff96f120f53102258811ae3cea544dab0337d89cb77d3', 'Work');
                INSERT INTO credit_cards VALUES('c2', 'Bad', 13, 99999, X'76313064a41d8674045689a27c9f4a0c5db9c0', '');
                """)
            let db = try ImportDatabase(current)
            let addresses = AutofillImport.chromiumAddresses(db)
            let ada = addresses.first
            check(addresses.count == 1 && ada?.name == "Ada Lovelace" && ada?.street == "12 Example Street" && ada?.line2 == "Flat 3"
                  && ada?.organization == "Engines Ltd" && ada?.postalCode == "N1 1AA" && ada?.email == "ada@example.com",
                  "Chromium addresses are read from their field tokens")
            let cards = AutofillImport.chromiumCards(db, key: { key })
            check(cards.cards.count == 1 && cards.cards.first?.number == "4111111111111111" && cards.cards.first?.expMonth == 4
                  && cards.cards.first?.expYear == 2031 && cards.cards.first?.nickname == "Work" && cards.skipped == 1,
                  "Chromium cards open with the Safe Storage key and a number that isn't a card's is skipped")
            let locked = AutofillImport.chromiumCards(db, key: { nil })
            check(locked.cards.isEmpty && locked.skipped == 2, "without the key every card is skipped, none is guessed")

            let legacy = root.appending(path: "Legacy")
            try BrowserImportChecks.database(legacy, sql: """
                CREATE TABLE autofill_profiles(guid TEXT, company_name TEXT, street_address TEXT, city TEXT, state TEXT, zipcode TEXT, country_code TEXT);
                CREATE TABLE autofill_profile_names(guid TEXT, full_name TEXT); CREATE TABLE autofill_profile_emails(guid TEXT, email TEXT);
                CREATE TABLE autofill_profile_phones(guid TEXT, number TEXT);
                INSERT INTO autofill_profiles VALUES('p', '', '1 Old Road', 'Springfield', 'IL', '62701', 'US');
                INSERT INTO autofill_profile_names VALUES('p', 'Grace Hopper'); INSERT INTO autofill_profile_phones VALUES('p', '+1 555 0100');
                """)
            let old = AutofillImport.chromiumAddresses(try ImportDatabase(legacy))
            check(old.count == 1 && old.first?.name == "Grace Hopper" && old.first?.phone == "+1 555 0100" && old.first?.region == "IL",
                  "older Chromium profiles keep their addresses")

            let long = String(repeating: "x", count: 5000)
            let firefoxJSON = try JSONSerialization.data(withJSONObject: [
                "version": 1,
                "addresses": [["given-name": "Alan", "family-name": "Turing", "street-address": "2 Sample Lane", "address-level2": "Wilmslow",
                               "postal-code": "SK9", "country": "GB", "tel": "+44 1625 000000", "organization": long],
                              ["unknown": 1]],
                "creditCards": [["cc-number-encrypted": "sealed"]],
            ])
            let firefox = try AutofillImport.firefox(firefoxJSON)
            check(firefox.addresses.count == 1 && firefox.addresses.first?.name == "Alan Turing" && firefox.addresses.first?.city == "Wilmslow"
                  && firefox.addresses.first?.organization.count == 256 && firefox.cards == 1,
                  "Firefox addresses import, long text is bounded and its sealed cards are counted")
            check((try? AutofillImport.firefox(Data("[1,2]".utf8))) == nil, "a Firefox file of another shape is refused")

            let store = AutofillStore(directory: root.appending(path: "Store"))
            let state = BrowserState(store: SessionStore(directory: root.appending(path: "Destination")))
            var data = BrowserImportData()
            data.addresses = addresses + firefox.addresses
            data.cards = cards.cards
            let first = await state.applyImport(data, selection: ImportSelection(), to: state.activeSpaceID, autofill: store)
            check(store.addresses.count == 2 && store.cards.count == 1 && store.cards.first?.last4 == "1111" && store.cards.first?.nickname == "Work"
                  && first.items.contains { $0.kind == "Cards" && $0.imported == 1 }, "imported addresses and cards are saved, the card sealed")
            check(store.cards.first.map { !String(decoding: $0.number, as: UTF8.self).contains("4111111111111111") } == true,
                  "an imported card number isn't stored in the clear")
            _ = await state.applyImport(data, selection: ImportSelection(), to: state.activeSpaceID, autofill: store)
            check(store.addresses.count == 2 && store.cards.count == 1, "importing again adds nothing twice")
            var none = ImportSelection(); none.addresses = false; none.cards = false
            let other = AutofillStore(directory: root.appending(path: "Unselected"))
            _ = await state.applyImport(data, selection: none, to: state.activeSpaceID, autofill: other)
            check(other.addresses.isEmpty && other.cards.isEmpty, "unselected addresses and cards stay out")

            // Extensions' desktop-app connections, copied from a browser on import: only well-formed ones.
            let hosts = root.appending(path: "Hosts"), chromium = root.appending(path: "Chromium")
            try FileManager.default.createDirectory(at: hosts, withIntermediateDirectories: true)
            func host(_ name: String, path: String = "/bin/cat", origins: [String] = ["chrome-extension://abcdefghijklmnopabcdefghijklmnop/"]) throws {
                let manifest: [String: Any] = ["name": name, "path": path, "type": "stdio", "allowed_origins": origins]
                try JSONSerialization.data(withJSONObject: manifest).write(to: hosts.appending(path: name.replacingOccurrences(of: "/", with: "-") + ".json"))
            }
            try host("com.example.good_host")
            try host("../escape")
            try host("com.example.missing", path: "/nonexistent/host")
            try host("com.example.web", origins: ["https://example.com/"])
            let found = ChromiumNativeHosts.collect(from: hosts)
            check(found.count == 1 && ChromiumNativeHosts.install(found, into: chromium) == 1
                  && FileManager.default.fileExists(atPath: chromium.appending(path: "NativeMessagingHosts/com.example.good_host.json").path),
                  "desktop-app connections copy only well-formed hosts, by their own name")
        } catch { check(false, "autofill import fixture: \(error.localizedDescription)") }
        print("IKTEST autofillimportchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
