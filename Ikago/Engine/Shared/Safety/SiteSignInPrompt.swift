import AppKit

/// Ikago's own prompt for a site (or proxy) that asks for a name and password before it shows a page (HTTP Basic,
/// Digest, NTLM), on both engines: a sheet on the tab's window, labelled with the host so a page can't pass it off as
/// another site's. What the person types goes straight back to the engine; Ikago keeps none of it.
@MainActor
enum SiteSignInPrompt {
    struct Request: Sendable {
        var host: String
        var port: Int
        var realm: String
        var proxy: Bool
        /// Whether the name and password travel encrypted (HTTPS, or a scheme that doesn't send the password itself).
        var secure: Bool
        /// Tries so far that the site refused.
        var failures: Int
    }

    struct Credentials: Sendable {
        var user: String
        var password: String
    }

    /// After this many refused tries the site gets no more prompts for this request: a loop can't lock the tab.
    static let maxFailures = 3

    #if DEBUG
    /// Checks answer in place of the person; `asked` records each request.
    static var answerForChecks: ((Request) -> Credentials?)?
    static var asked: [Request] = []
    #endif

    static func ask(_ request: Request, on window: NSWindow?) async -> Credentials? {
        guard request.failures < maxFailures else { return nil }
        #if DEBUG
        if let answer = answerForChecks { asked.append(request); return answer(request) }
        #endif
        guard let window, window.attachedSheet == nil else { return nil }
        let alert = NSAlert()
        let host = request.port > 0 && ![80, 443].contains(request.port) ? "\(request.host):\(request.port)" : request.host
        alert.messageText = request.proxy ? "Sign in to the proxy \(host)" : "Sign in to \(host)"
        var notes: [String] = []
        if request.failures > 0 { notes.append("That name or password wasn’t accepted.") }
        if !request.realm.isEmpty { notes.append("The site says: “\(request.realm.prefix(200))”") }
        if !request.secure { notes.append("This connection isn’t private, so others on the network could see your password.") }
        alert.informativeText = notes.joined(separator: "\n\n")
        alert.icon = NSImage(systemSymbolName: request.secure ? "lock" : "lock.open", accessibilityDescription: nil)
        let user = NSTextField(string: "")
        user.placeholderString = "Name"
        user.contentType = .username
        let password = NSSecureTextField(string: "")
        password.placeholderString = "Password"
        password.contentType = .password
        let stack = NSStackView(views: [user, password])
        stack.orientation = .vertical
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 260, height: 56)
        for field in [user, password] { field.widthAnchor.constraint(equalToConstant: 260).isActive = true }
        alert.accessoryView = stack
        alert.addButton(withTitle: "Sign In")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = user
        let response = await alert.beginSheetModal(for: window)
        guard response == .alertFirstButtonReturn else { return nil }
        return Credentials(user: user.stringValue, password: password.stringValue)
    }
}
