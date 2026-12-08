import Foundation

/// A note's text as shown: web links open, and `#tags` pick that tag on the Notes page.
enum NoteText {
    static let tagScheme = "ikago-note-tag"

    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        let whole = NSRange(text.startIndex..., in: text)
        let links = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        links?.enumerateMatches(in: text, range: whole) { match, _, _ in
            guard let match, let url = match.url, AddressResolver.isWebURL(url.absoluteString),
                  let range = Range(match.range, in: result) else { return }
            result[range].link = url
        }
        let tags = try? NSRegularExpression(pattern: #"(?:^|(?<=\s))#([\p{L}\p{N}_-]+)"#)
        tags?.enumerateMatches(in: text, range: whole) { match, _, _ in
            guard let match, let name = Range(match.range(at: 1), in: text), let range = Range(match.range, in: result),
                  result[range].link == nil else { return }
            result[range].link = URL(string: "\(tagScheme)://\(text[name].lowercased().addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? "")")
            result[range].inlinePresentationIntent = .stronglyEmphasized
        }
        return result
    }

    /// The tag a tapped link stands for, if it is one.
    static func tag(of url: URL) -> String? {
        url.scheme == tagScheme ? url.host(percentEncoded: false) : nil
    }
}
