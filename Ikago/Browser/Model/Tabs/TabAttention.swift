import Foundation

/// What a tab shows to say its page has news, like a Dock badge: a count when the page says how many, else a dot.
/// Runtime only, never saved: a restored tab starts with none until its page reports again.
enum TabAttention: Equatable {
    case none
    case dot
    case count(Int)

    /// A count is kept at most this, whatever the page claims (a title is outside data).
    static let largest = 999
    /// What a badge shows for a count: the number to 99, then "99+".
    static let displayLimit = 99

    /// Well-known mail titles that carry the count after a label rather than first: "Inbox (12) - me@example.com - Gmail".
    private static let mailboxLabels = ["Inbox", "Posteingang", "Boîte de réception", "Bandeja de entrada"]
    /// Markers a messaging site puts before its name when something is new but not how much: "* Slack", "! Slack".
    private static let markers: Set<Character> = ["*", "!", "•", "●"]

    /// What a page title says: "(3) WhatsApp" and "[3] Chat" a count, "Inbox (12) - …" a count, "* Slack" a dot.
    /// Only the start of the title is read, and any number is capped, so no title can trap or mislead the badge.
    init(title: String) {
        let head = Substring(title.prefix(160)).drop(while: \.isWhitespace)
        self = Self.leading(head) ?? Self.mailbox(head) ?? Self.marked(head) ?? .none
    }

    /// "(3) …" or "[3] …". A zero count means nothing is new, and says so (not nil).
    private static func leading(_ head: Substring) -> TabAttention? {
        guard let open = head.first, open == "(" || open == "[" else { return nil }
        return count(in: head.dropFirst(), closing: open == "(" ? ")" : "]")?.attention
    }

    /// "Inbox (12) - …" or "Inbox (12)". The label must be a known one: "Dune (2021) - Film" is not mail.
    private static func mailbox(_ head: Substring) -> TabAttention? {
        for label in mailboxLabels where head.hasPrefix(label + " (") {
            guard let found = count(in: head.dropFirst(label.count + 2), closing: ")"),
                  found.rest.isEmpty || found.rest.hasPrefix(" - ") || found.rest.hasPrefix(" | ") else { return nil }
            return found.attention
        }
        return nil
    }

    private static func marked(_ head: Substring) -> TabAttention? {
        guard let first = head.first, markers.contains(first), head.dropFirst().first == " " else { return nil }
        return .dot
    }

    /// Digits (optionally a trailing "+") then `closing`: the count, and what follows it.
    private static func count(in text: Substring, closing: Character) -> (attention: TabAttention, rest: Substring)? {
        var value = 0
        var rest = text
        while let digit = rest.first, digit.isASCII, let number = digit.wholeNumberValue {
            value = min(value * 10 + number, largest)
            rest = rest.dropFirst()
        }
        guard rest.count < text.count else { return nil }
        // "99+" means more than the page cares to count.
        if rest.first == "+" { rest = rest.dropFirst(); if value > 0 { value = max(value, displayLimit + 1) } }
        guard rest.first == closing else { return nil }
        return (value > 0 ? .count(value) : .none, rest.dropFirst())
    }

    /// The badge's number: "7", or "99+" past the limit.
    var countText: String? {
        guard case .count(let number) = self else { return nil }
        return number > Self.displayLimit ? "\(Self.displayLimit)+" : "\(number)"
    }

    /// Said by VoiceOver after the tab's title.
    var spokenLabel: String? {
        switch self {
        case .none: nil
        case .dot: "new activity"
        case .count: countText.map { "\($0) unread" }
        }
    }

    /// The tab on screen needs no dot (the person is looking at it), but a count stays, like a Dock badge.
    func visible(whileActive active: Bool) -> TabAttention { active && self == .dot ? .none : self }
}
