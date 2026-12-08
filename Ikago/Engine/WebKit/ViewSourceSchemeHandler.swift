import WebKit

/// Answers `view-source:` addresses in WebKit tabs with `PageSource.document`: the source its tab captured, or else the
/// page fetched again with the Space's cookies (never stored, never logged). One per Space, since cookies are.
@MainActor
final class ViewSourceSchemeHandler: NSObject, WKURLSchemeHandler {
    private let store: WKWebsiteDataStore
    private var running: Set<ObjectIdentifier> = []

    init(store: WKWebsiteDataStore) { self.store = store }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        running.insert(id)
        guard let address = task.request.url, let page = PageSource.page(of: address.absoluteString) else {
            return finish(task, PageSource.document("This address has no page to show the source of.", url: ""), id: id)
        }
        if let source = PageSource.take(page.absoluteString) {
            return finish(task, PageSource.document(source, url: page.absoluteString), id: id)
        }
        Task {
            let source = await fetch(page)
            finish(task, PageSource.document(source, url: page.absoluteString), id: id)
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        running.remove(ObjectIdentifier(task))
    }

    private func finish(_ task: WKURLSchemeTask, _ html: String, id: ObjectIdentifier) {
        guard running.remove(id) != nil, let url = task.request.url else { return }
        let data = Data(html.utf8)
        task.didReceive(URLResponse(url: url, mimeType: "text/html", expectedContentLength: data.count, textEncodingName: "utf-8"))
        task.didReceive(data)
        task.didFinish()
    }

    /// The page as the server sends it to this Space: its cookies, no cache, HTTPS-only mode respected.
    private func fetch(_ page: URL) async -> String {
        guard !BrowserSecurity.shared.requiresHTTPS(page) || page.scheme?.lowercased() == "https" else {
            return "HTTPS-only mode blocked this insecure address."
        }
        let cookies = await store.httpCookieStore.allCookies().filter { cookie in
            guard let host = page.host?.lowercased() else { return false }
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return (host == domain || host.hasSuffix("." + domain)) && page.path.hasPrefix(cookie.path)
                && (!cookie.isSecure || page.scheme?.lowercased() == "https")
        }
        var request = URLRequest(url: page, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        for (field, value) in HTTPCookie.requestHeaderFields(with: cookies) { request.setValue(value, forHTTPHeaderField: field) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            return PageSource.text(data, encoding: response.textEncodingName)
        } catch {
            return "The source could not be loaded: \(error.localizedDescription)"
        }
    }
}
