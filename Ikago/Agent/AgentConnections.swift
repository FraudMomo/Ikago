import AppKit
import Foundation
import Observation

/// One-click connections (Settings ▸ Agents): writes Ikago's entry into the settings of the agents installed on this
/// Mac, so the person doesn't copy anything. It touches only the entry named `ikago`, keeps the rest of each file as it
/// was, and never connects an agent the person didn't ask for. The token ends up in that agent's own settings file,
/// as it does when the person copies the setup by hand.
///
/// - Claude (the app) starts `ikago-mcp` (`AgentBridge/`), since its settings only take programs to start.
/// - Claude Code (the terminal tool, and the Claude app's Code tab) reads `~/.claude.json`.
/// - Codex (the terminal tool and the app) reads `~/.codex/config.toml`.
@MainActor @Observable
final class AgentConnections {
    static let shared = AgentConnections()

    enum Client: String, CaseIterable, Identifiable {
        case claude, claudeCode, codex
        var id: String { rawValue }

        /// The settings file, by the name the person knows it by.
        var fileName: String {
            switch self {
            case .claude: "claude_desktop_config.json"
            case .claudeCode: "~/.claude.json"
            case .codex: "~/.codex/config.toml"
            }
        }

        /// What the person does so the agent loads a new entry: each reads its settings only when it starts.
        var restartNote: String {
            switch self {
            case .claude: "Connected. You may need to restart Claude, and any open Claude Code sessions, before they see Ikago."
            case .claudeCode: "Connected. Start a new Claude Code session, or restart Claude, before it sees Ikago."
            case .codex: "Connected. You may need to restart Codex before it sees Ikago."
            }
        }
    }

    enum Status: Equatable {
        case notInstalled, notConnected, connected
        /// An `ikago` entry that differs from what Ikago would write now: the token, the port or the app moved.
        case outOfDate
    }

    private(set) var statuses: [Client: Status] = [:]
    /// Why the last attempt on an agent failed, in plain words (never with the token).
    private(set) var errors: [Client: String] = [:]
    /// Agents whose entry was written since Ikago started: they pick it up when they next start.
    private(set) var needsRestart: Set<Client> = []

    /// Where the agents keep their settings: this Mac's home folder, and a temporary one in test mode.
    @ObservationIgnored var home = WebProfiles.isTestMode
        ? FileManager.default.temporaryDirectory.appending(path: "ikago-agent-home-\(UUID().uuidString)")
        : FileManager.default.homeDirectoryForCurrentUser

    private struct ConfigError: Error { let message: String }

    func status(_ client: Client) -> Status { statuses[client] ?? .notInstalled }

    // MARK: Reading

    /// Reads each agent's settings. Called when Settings appears, not on every redraw.
    func refresh() {
        errors = [:]
        for client in Client.allCases { refresh(client) }
    }

    private func refresh(_ client: Client) {
        do {
            statuses[client] = try currentStatus(client)
        } catch {
            statuses[client] = isInstalled(client) ? .notConnected : .notInstalled
            errors[client] = (error as? ConfigError)?.message
        }
    }

    func isInstalled(_ client: Client) -> Bool {
        func has(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home.appending(path: path).path) }
        func app(_ bundleID: String) -> Bool { !WebProfiles.isTestMode && NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }
        switch client {
        case .claude: return app("com.anthropic.claudefordesktop") || has("Library/Application Support/Claude")
        case .claudeCode: return has(".claude.json") || has(".claude")
        case .codex: return app("com.openai.codex") || has(".codex")
        }
    }

    func file(_ client: Client) -> URL {
        switch client {
        case .claude: home.appending(path: "Library/Application Support/Claude/claude_desktop_config.json")
        case .claudeCode: home.appending(path: ".claude.json")
        case .codex: home.appending(path: ".codex/config.toml")
        }
    }

    /// The entry a JSON-settings agent gets.
    private func entry(_ client: Client, endpoint: String, token: String) -> [String: Any] {
        client == .claude
            ? AgentSetup.bridgeEntry(endpoint: endpoint, token: token)
            : ["type": "http", "url": endpoint, "headers": ["Authorization": "Bearer \(token)"]]
    }

    private func currentStatus(_ client: Client) throws -> Status {
        guard isInstalled(client) else { return .notInstalled }
        let endpoint = AgentServer.shared.endpoint
        let token = endpoint == nil ? nil : AgentCredentials.token
        if client == .codex {
            let ikago = Self.toml(try readText(file(client))).ikago
            guard !ikago.isEmpty else { return .notConnected }
            guard let endpoint, let token else { return .connected }
            return Self.meaningful(ikago) == Self.meaningful(Self.table(endpoint: endpoint, token: token).components(separatedBy: "\n")) ? .connected : .outOfDate
        }
        guard let existing = try readJSON(client).servers["ikago"] else { return .notConnected }
        guard let endpoint, let token else { return .connected }
        var wanted = entry(client, endpoint: endpoint, token: token)
        // Any Ikago's bridge will do (the installed one, Ikago Test), as long as it is still there: otherwise copies
        // of Ikago launched in turn would keep rewriting the path.
        if client == .claude, let command = (existing as? [String: Any])?["command"] as? String,
           command.hasSuffix("/Contents/Helpers/ikago-mcp"), FileManager.default.isExecutableFile(atPath: command) {
            wanted["command"] = command
        }
        return NSDictionary(dictionary: wanted).isEqual(existing) ? .connected : .outOfDate
    }

    // MARK: Changing

    func connect(_ client: Client) { change(client, connecting: true) }

    func disconnect(_ client: Client) { change(client, connecting: false) }

    /// Rewrites the entries that are out of date, and only those: after the token is reset, or Ikago or its port moved.
    func updateConnected() {
        for client in Client.allCases where (try? currentStatus(client)) == .outOfDate { connect(client) }
    }

    private func change(_ client: Client, connecting: Bool) {
        errors[client] = nil
        do {
            var credentials: (endpoint: String, token: String)?
            if connecting {
                guard let endpoint = AgentServer.shared.endpoint else { throw ConfigError(message: "Ikago's agent server isn't running yet.") }
                credentials = (endpoint, AgentCredentials.token)
            }
            try write(client, credentials)
            if connecting { needsRestart.insert(client) } else { needsRestart.remove(client) }
        } catch {
            errors[client] = (error as? ConfigError)?.message ?? "Ikago couldn't save \(client.fileName)."
        }
        refresh(client)
    }

    /// Adds Ikago's entry (with `credentials`) or removes it (without), leaving everything else in the file as it was.
    private func write(_ client: Client, _ credentials: (endpoint: String, token: String)?) throws {
        let url = file(client)
        if client == .codex {
            let parts = Self.toml(try readText(url))
            if credentials == nil && parts.ikago.isEmpty { return }
            if parts.unsupported { throw ConfigError(message: "\(client.fileName) already sets up ikago in a way Ikago can't edit, so it left the file alone.") }
            var lines = parts.kept
            while let last = lines.last, last.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { lines.removeLast() }
            let kept = lines.joined(separator: "\n")
            let added = credentials.map { Self.table(endpoint: $0.endpoint, token: $0.token) } ?? ""
            let result = kept.isEmpty ? added : added.isEmpty ? kept + "\n" : kept + "\n\n" + added
            return try save(Data(result.utf8), to: url, client)
        }
        var (root, servers) = try readJSON(client)
        if credentials == nil && servers["ikago"] == nil { return }
        servers["ikago"] = credentials.map { entry(client, endpoint: $0.endpoint, token: $0.token) }
        root["mcpServers"] = servers
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: options) else {
            throw ConfigError(message: "Ikago couldn't write \(client.fileName).")
        }
        try save(data, to: url, client)
    }

    // MARK: Files

    private func readText(_ url: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: url.path) else { return "" }
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
            throw ConfigError(message: "Ikago couldn't read \(url.lastPathComponent).")
        }
        return text
    }

    /// A JSON settings file whole, and the `mcpServers` in it. A missing or empty file is an empty one; one that isn't
    /// JSON is refused, so it is never overwritten.
    private func readJSON(_ client: Client) throws -> (root: [String: Any], servers: [String: Any]) {
        let text = try readText(file(client))
        var root: [String: Any] = [:]
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else {
                throw ConfigError(message: "\(client.fileName) isn't valid JSON, so Ikago left it alone.")
            }
            root = object
        }
        guard root["mcpServers"] == nil || root["mcpServers"] is [String: Any] else {
            throw ConfigError(message: "\(client.fileName) has an mcpServers entry Ikago can't edit, so it left the file alone.")
        }
        return (root, root["mcpServers"] as? [String: Any] ?? [:])
    }

    /// Replaces the file in one step, with the permissions it had (private to the person for a new one), so the token
    /// is never readable by others, not even briefly. A link to the file (a dotfiles folder) keeps pointing at it.
    private func save(_ data: Data, to url: URL, _ client: Client) throws {
        let manager = FileManager.default
        let target = url.resolvingSymlinksInPath()
        let folder = target.deletingLastPathComponent()
        let mode = (try? manager.attributesOfItem(atPath: target.path)[.posixPermissions]) as? NSNumber
        let temporary = folder.appending(path: ".\(target.lastPathComponent).ikago")
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            try? manager.removeItem(at: temporary)
            let permissions = mode ?? NSNumber(value: 0o600)
            guard manager.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: permissions]) else {
                throw ConfigError(message: "Ikago couldn't save \(client.fileName).")
            }
            try manager.setAttributes([.posixPermissions: permissions], ofItemAtPath: temporary.path)
            try data.write(to: temporary)
            if mode == nil { try manager.moveItem(at: temporary, to: target) } else { _ = try manager.replaceItemAt(target, withItemAt: temporary) }
        } catch {
            try? manager.removeItem(at: temporary)
            throw (error as? ConfigError) ?? ConfigError(message: "Ikago couldn't save \(client.fileName).")
        }
    }

    // MARK: Codex's TOML

    /// A TOML file's lines, apart: the ones outside Ikago's tables (`[mcp_servers.ikago]` and the tables under it, each
    /// to the next line that starts with `[`), the ones inside, and whether `ikago` is also defined in a way tables
    /// don't show (a dotted key, an inline table), which Ikago can't edit and so refuses.
    private static func toml(_ text: String) -> (kept: [String], ikago: [String], unsupported: Bool) {
        func plain<S: StringProtocol>(_ text: S) -> String { String(text.filter { !$0.isWhitespace && $0 != "\"" && $0 != "'" }) }
        var kept: [String] = [], ikago: [String] = []
        var inside = false, unsupported = false, section = ""
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") {
                section = plain(trimmed.drop { $0 == "[" }.prefix { $0 != "]" })
                inside = section == "mcp_servers.ikago" || section.hasPrefix("mcp_servers.ikago.")
            }
            if inside { ikago.append(line); continue }
            kept.append(line)
            let key = plain(trimmed.prefix { $0 != "=" })
            if section.isEmpty, key.hasPrefix("mcp_servers.ikago") || (key == "mcp_servers" && trimmed.contains("ikago")) { unsupported = true }
            if section == "mcp_servers", key == "ikago" || key.hasPrefix("ikago.") { unsupported = true }
        }
        return (kept, ikago, unsupported)
    }

    /// Ikago's table, as it is written.
    private static func table(endpoint: String, token: String) -> String {
        "[mcp_servers.ikago]\nurl = \(quoted(endpoint))\nhttp_headers = { \"Authorization\" = \(quoted("Bearer " + token)) }\n"
    }

    private static func quoted(_ text: String) -> String {
        let escaped = text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\t", with: "\\t")
        return "\"" + escaped + "\""
    }

    /// The lines that say something, without spacing: comments and blank lines don't make an entry differ.
    private static func meaningful(_ lines: [String]) -> [String] {
        lines.map { $0.filter { !$0.isWhitespace } }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }
}
