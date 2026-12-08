import Foundation

/// Dates as feeds and GitHub write them: "2024-05-01T12:30:00Z" (ISO 8601, any zone, optional fraction) and
/// "Wed, 01 May 2024 12:30:00 +0200" (RFC 822, also with a zone name). Outside data, so each part is checked before it is
/// used and anything odd is nil, never a crash: no formatter, and no arithmetic that a huge number could overflow.
enum LiveFeedDate {
    static func parse(_ text: String) -> Date? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= 64, text.allSatisfy(\.isASCII) else { return nil }
        return iso8601(text) ?? rfc822(text)
    }

    // MARK: ISO 8601

    private static func iso8601(_ text: String) -> Date? {
        let halves = text.split(maxSplits: 1, whereSeparator: { "Tt ".contains($0) })
        guard let first = halves.first else { return nil }
        let date = first.split(separator: "-", omittingEmptySubsequences: false)
        guard date.count == 3, date[0].count == 4, date[1].count == 2, date[2].count == 2,
              let year = number(date[0]), let month = number(date[1]), let day = number(date[2]) else { return nil }
        guard halves.count == 2 else { return seconds(year, month, day, 0, 0, 0, offset: 0) }
        var time = halves[1]
        var offset = 0
        if let zone = time.firstIndex(where: { "Zz+-".contains($0) }) {
            guard let found = zoneOffset(time[zone...]) else { return nil }
            offset = found
            time = time[..<zone]
        }
        let parts = time.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count), parts[0].count == 2, parts[1].count == 2,
              let hour = number(parts[0]), let minute = number(parts[1]) else { return nil }
        var second = 0
        var fraction = 0.0
        if parts.count == 3 {
            let pieces = parts[2].split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
            guard pieces[0].count == 2, let whole = number(pieces[0]) else { return nil }
            second = whole
            if pieces.count == 2 {
                guard (1...9).contains(pieces[1].count), let digits = number(pieces[1]) else { return nil }
                fraction = Double(digits) / pow(10, Double(pieces[1].count))
            }
        }
        return seconds(year, month, day, hour, minute, second, offset: offset).map { $0.addingTimeInterval(fraction) }
    }

    /// "Z", "+02:00", "+0200" or "+02", in seconds east of UTC.
    private static func zoneOffset(_ zone: Substring) -> Int? {
        if zone == "Z" || zone == "z" { return 0 }
        guard let sign = zone.first, sign == "+" || sign == "-" else { return nil }
        let digits = zone.dropFirst().filter { $0 != ":" }
        guard digits.count == 2 || digits.count == 4, let value = number(digits) else { return nil }
        let hours = digits.count == 2 ? value : value / 100, minutes = digits.count == 2 ? 0 : value % 100
        guard hours <= 23, minutes <= 59 else { return nil }
        return (sign == "+" ? 1 : -1) * (hours * 3600 + minutes * 60)
    }

    // MARK: RFC 822

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let zones = ["gmt": 0, "ut": 0, "utc": 0, "z": 0, "est": -5, "edt": -4, "cst": -6, "cdt": -5,
                                "mst": -7, "mdt": -6, "pst": -8, "pdt": -7]

    private static func rfc822(_ text: String) -> Date? {
        var words = text.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        // The weekday is only decoration.
        if let first = words.first, first.count == 3, first.allSatisfy(\.isLetter), !months.contains(first.lowercased()) { words.removeFirst() }
        guard words.count >= 4, let day = number(words[0]), let month = months.firstIndex(of: words[1].prefix(3).lowercased()),
              var year = number(words[2]) else { return nil }
        // Two-digit years, as the standard reads them.
        if words[2].count == 2 { year += year < 50 ? 2000 : 1900 }
        let clock = words[3].split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(clock.count), let hour = number(clock[0]), let minute = number(clock[1]),
              let second = clock.count == 3 ? number(clock[2]) : 0 else { return nil }
        var offset = 0
        if words.count > 4 {
            let zone = words[4].lowercased()
            if let hours = zones[zone] { offset = hours * 3600 }
            else if let found = zoneOffset(Substring(words[4])) { offset = found }
            else { return nil }
        }
        return seconds(year, month + 1, day, hour, minute, second, offset: offset)
    }

    // MARK: Numbers

    /// Plain ASCII digits, at most nine of them: so no value can overflow what is done with it.
    private static func number<S: StringProtocol>(_ text: S) -> Int? {
        guard (1...9).contains(text.count), text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(text)
    }

    /// Seconds since 1970 for a civil date and time (days from civil, Howard Hinnant's algorithm), 1970 to 2200 only.
    private static func seconds(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int, offset: Int) -> Date? {
        guard (1970...2200).contains(year), (1...12).contains(month), (1...31).contains(day),
              hour <= 23, minute <= 59, second <= 60 else { return nil }
        let y = month <= 2 ? year - 1 : year
        let era = y / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        let days = era * 146_097 + dayOfEra - 719_468
        return Date(timeIntervalSince1970: TimeInterval(days * 86_400 + hour * 3600 + minute * 60 + second - offset))
    }
}
