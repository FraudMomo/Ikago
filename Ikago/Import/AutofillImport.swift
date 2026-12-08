import Foundation

/// A card read from another browser, its number in the clear only until Ikago seals it (`AutofillStore.saveCard`).
/// Never logged or written anywhere else.
struct ImportedCard: Sendable {
    var number: String
    var name: String
    var expMonth: Int
    var expYear: Int
    var nickname: String
}

/// Addresses and payment cards from other browsers' autofill: Chromium's `Web Data` (its addresses, and its cards,
/// whose numbers are sealed with the browser's Safe Storage key, as its cookies are) and Firefox's
/// `autofill-profiles.json` (addresses only: its card numbers are sealed to Firefox's own key). Text is bounded and
/// numbers are checked before use: these are other apps' files.
enum AutofillImport {
    static let maxItems = 500

    // MARK: Chromium

    /// Chromium's field types, in `address_type_tokens` (`FieldType` in Chromium's source).
    private enum Token: Int64 {
        case first = 3, last = 5, full = 7, email = 9, phone = 14, line1 = 30, line2 = 31, city = 33, state = 34, zip = 35,
             country = 36, company = 60, street = 77
    }

    /// Every address in a Chromium profile's `Web Data`, from the current tables (`addresses`, or `local_addresses`
    /// before that) or the older `autofill_profiles` ones.
    static func chromiumAddresses(_ db: ImportDatabase) -> [AutofillAddress] {
        for (table, tokens) in [("local_addresses", "local_addresses_type_tokens"), ("addresses", "address_type_tokens")] {
            guard let rows = try? db.rows("SELECT t.guid, t.type, t.value FROM \(tokens) t JOIN \(table) a ON a.guid = t.guid LIMIT 20000"),
                  !rows.isEmpty else { continue }
            var byID: [String: [Token: String]] = [:], order: [String] = []
            for row in rows {
                guard let guid = row["guid"] as? String, let type = (row["type"] as? Int64).flatMap(Token.init(rawValue:)),
                      let value = row["value"] as? String, !value.isEmpty else { continue }
                if byID[guid] == nil { order.append(guid) }
                byID[guid, default: [:]][type] = value
            }
            return order.prefix(maxItems).compactMap { guid in
                let t = byID[guid] ?? [:]
                let name = t[.full] ?? [t[.first], t[.last]].compactMap { $0 }.joined(separator: " ")
                let lines = (t[.street] ?? "").split(separator: "\n", maxSplits: 1).map(String.init)
                return address(name: name, organization: t[.company], street: t[.line1] ?? lines.first, line2: t[.line2] ?? lines.dropFirst().first,
                               city: t[.city], region: t[.state], postalCode: t[.zip], country: t[.country], email: t[.email], phone: t[.phone])
            }
        }
        // Before Chromium 117: one row per profile, with names, emails and phones in tables of their own.
        guard let rows = try? db.rows("SELECT guid, company_name, street_address, city, state, zipcode, country_code FROM autofill_profiles LIMIT \(maxItems)")
        else { return [] }
        func first(_ table: String, _ column: String) -> [String: String] {
            let rows = (try? db.rows("SELECT guid, \(column) FROM \(table) LIMIT 20000")) ?? []
            var out: [String: String] = [:]
            for row in rows { if let guid = row["guid"] as? String, let value = row[column] as? String, !value.isEmpty, out[guid] == nil { out[guid] = value } }
            return out
        }
        let names = first("autofill_profile_names", "full_name"), emails = first("autofill_profile_emails", "email")
        let phones = first("autofill_profile_phones", "number")
        return rows.compactMap { row in
            guard let guid = row["guid"] as? String else { return nil }
            let lines = (row["street_address"] as? String ?? "").split(separator: "\n", maxSplits: 1).map(String.init)
            return address(name: names[guid], organization: row["company_name"] as? String, street: lines.first, line2: lines.dropFirst().first,
                           city: row["city"] as? String, region: row["state"] as? String, postalCode: row["zipcode"] as? String,
                           country: row["country_code"] as? String, email: emails[guid], phone: phones[guid])
        }
    }

    /// Chromium's saved cards; `skipped` couldn't be opened (no key, or a number that isn't a card's).
    static func chromiumCards(_ db: ImportDatabase, key: () -> Data?) -> (cards: [ImportedCard], skipped: Int) {
        let columns = "name_on_card, expiration_month, expiration_year, card_number_encrypted"
        guard let rows = (try? db.rows("SELECT \(columns), nickname FROM credit_cards LIMIT \(maxItems)"))
                ?? (try? db.rows("SELECT \(columns), '' AS nickname FROM credit_cards LIMIT \(maxItems)")),
              !rows.isEmpty else { return ([], 0) }
        guard let key = key() else { return ([], rows.count) }
        var cards: [ImportedCard] = [], skipped = 0
        for row in rows {
            guard let sealed = row["card_number_encrypted"] as? Data,
                  let number = ChromiumCookieCrypto.decrypt(sealed, key: key, domain: "", databaseVersion: 0)?.filter(\.isNumber),
                  AutofillStore.isCardNumber(number) else { skipped += 1; continue }
            cards.append(ImportedCard(number: number, name: text(row["name_on_card"] as? String), expMonth: month(row["expiration_month"]),
                                      expYear: year(row["expiration_year"]), nickname: text(row["nickname"] as? String)))
        }
        return (cards, skipped)
    }

    // MARK: Firefox

    /// Firefox's `autofill-profiles.json`: its addresses, and how many cards it had (they can't be opened).
    static func firefox(_ data: Data) throws -> (addresses: [AutofillAddress], cards: Int) {
        guard data.count <= 8_000_000, let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ImportFileParser.error("Firefox’s saved addresses couldn’t be read.")
        }
        let entries = (root["addresses"] as? [[String: Any]] ?? []).prefix(maxItems)
        let addresses = entries.compactMap { entry -> AutofillAddress? in
            func value(_ key: String) -> String? { entry[key] as? String }
            let name = value("name") ?? [value("given-name"), value("additional-name"), value("family-name")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            let lines = (value("street-address") ?? "").split(separator: "\n", maxSplits: 1).map(String.init)
            return address(name: name, organization: value("organization"), street: lines.first, line2: lines.dropFirst().first,
                           city: value("address-level2"), region: value("address-level1"), postalCode: value("postal-code"),
                           country: value("country"), email: value("email"), phone: value("tel"))
        }
        return (Array(addresses), (root["creditCards"] as? [Any])?.count ?? 0)
    }

    // MARK: Values

    private static func address(name: String?, organization: String?, street: String?, line2: String?, city: String?, region: String?,
                                postalCode: String?, country: String?, email: String?, phone: String?) -> AutofillAddress? {
        let address = AutofillAddress(name: text(name), organization: text(organization), street: text(street), line2: text(line2),
                                      city: text(city), region: text(region), postalCode: text(postalCode), country: text(country),
                                      email: text(email), phone: text(phone))
        return address.isEmpty ? nil : address
    }

    private static func text(_ value: String?) -> String {
        String((value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(256))
    }

    /// 1–12, or 0 when the file has none that makes sense.
    private static func month(_ value: Any?) -> Int {
        guard let raw = value as? Int64, (1...12).contains(raw) else { return 0 }
        return Int(raw)
    }

    private static func year(_ value: Any?) -> Int {
        guard let raw = value as? Int64, (0...9999).contains(raw) else { return 0 }
        return Int(raw)
    }
}
