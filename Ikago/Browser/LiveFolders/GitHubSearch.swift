import Foundation

/// GitHub's issue search (`/search/issues`), for the three GitHub sources of a live folder: the request, and its answer.
/// The token, when there is one, goes only to GitHub's own API address.
enum GitHubSearch {
    /// GitHub's API. Checks point it at a local server.
    nonisolated(unsafe) static var base = URL(string: "https://api.github.com")!

    static func query(for kind: LiveSource.Kind, user: String) -> String? {
        switch kind {
        case .feed: nil
        case .githubAuthored: "is:pr is:open author:\(user)"
        case .githubReviews: "is:pr is:open review-requested:\(user)"
        case .githubAssigned: "is:issue is:open assignee:\(user)"
        }
    }

    /// The search for `kind` and `user`, with the token only when the address is GitHub's own.
    static func request(for kind: LiveSource.Kind, user: String, token: String?) -> URLRequest? {
        guard let query = query(for: kind, user: user), var parts = URLComponents(url: base.appending(path: "search/issues"), resolvingAgainstBaseURL: false) else { return nil }
        parts.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "sort", value: "updated"),
                            URLQueryItem(name: "order", value: "desc"), URLQueryItem(name: "per_page", value: "\(LiveSource.maxItems)")]
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let token, !token.isEmpty, sendsToken(to: url) { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        return request
    }

    /// Only requests to the API's own scheme, host and port carry the token.
    static func sendsToken(to url: URL) -> Bool {
        url.scheme?.lowercased() == base.scheme?.lowercased() && url.host?.lowercased() == base.host?.lowercased() && url.port == base.port
    }

    /// The items of an answer, newest update first. Entries that lack a link or title are left out, the rest is read as is;
    /// a body that isn't a search answer is nil.
    static func parse(_ data: Data) -> [LiveItem]? {
        guard data.count <= LiveFeedParser.maxBytes,
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entries = root["items"] as? [Any] else { return nil }
        var items: [LiveItem] = []
        for case let entry as [String: Any] in entries.prefix(LiveFeedParser.maxEntries) {
            guard let link = entry["html_url"] as? String, link.utf8.count <= LiveSource.maxLength, AddressResolver.isWebURL(link),
                  let title = entry["title"] as? String else { continue }
            var label = title
            if let repository = (entry["repository_url"] as? String).flatMap({ URL(string: $0) })?.pathComponents.suffix(2),
               repository.count == 2, let number = entry["number"] as? Int, (0...999_999_999).contains(number) {
                label += " · \(repository.joined(separator: "/"))#\(number)"
            }
            let date = (entry["updated_at"] as? String).flatMap(LiveFeedDate.parse)
            items.append(LiveItem(id: link, title: String(label.prefix(LiveItem.maxTitle)), url: link, date: date))
        }
        return items
    }

    /// What GitHub's refusal means to the person.
    static func message(forStatus status: Int) -> String {
        switch status {
        case 401: "GitHub didn’t accept the token."
        case 403, 429: "GitHub’s limit was reached. Add a token in Edit Source, or try again later."
        case 422: "GitHub doesn’t know that user."
        default: "GitHub answered \(status)."
        }
    }
}

/// The optional personal access token for GitHub live folders (private repositories, and a higher limit). One for the
/// profile, sealed on this Mac (`SealedStorage`) in a file of its own: never in the session, never plain, never logged.
enum GitHubAccess {
    private static var file: URL { SessionStore.standard.directory.appending(path: "github.sealed") }

    static var token: String? {
        guard let data = try? Data(contentsOf: file), let plain = try? SealedStorage.open(data),
              let text = String(data: plain, encoding: .utf8), !text.isEmpty else { return nil }
        return text
    }

    static var hasToken: Bool { token != nil }

    /// Seals and keeps `token` (spaces around it dropped); false when it could not be sealed. An empty one removes it.
    @discardableResult
    static func save(_ token: String) -> Bool {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { remove(); return true }
        guard isUsable(token), let sealed = try? SealedStorage.seal(Data(token.utf8)) else { return false }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try sealed.write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return true
        } catch { return false }
    }

    /// Whether `token` could be one: short, and plain characters without spaces. (Empty is fine: it means none.)
    static func isUsable(_ token: String) -> Bool {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.utf8.count <= 512 && token.allSatisfy { $0.isASCII && !$0.isWhitespace }
    }

    static func remove() { try? FileManager.default.removeItem(at: file) }
}
