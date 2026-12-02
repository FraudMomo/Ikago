#if DEBUG
import Foundation

/// One-click agent connections (`AgentConnections`) against a temporary home folder, never the real one: each agent's
/// file gets only Ikago's entry and keeps the rest, connecting twice leaves one entry, disconnecting restores the file,
/// a file that isn't valid is refused and untouched, and Reset Token brings only the connected ones up to date.
@MainActor
enum AgentConnectionChecks {
    typealias Client = AgentConnections.Client

    /// Fake installed agents in the connections' home, each with settings of its own that must survive.
    static func makeHome(_ clients: [Client] = Client.allCases) {
        let connections = AgentConnections.shared
        for client in clients {
            let text: String = switch client {
            case .claude: #"{"mcpServers": {"other": {"command": "/usr/bin/true"}}, "theme": "dark"}"#
            case .claudeCode: #"{"numStartups": 7, "mcpServers": {"other": {"type": "http", "url": "https://example.test/mcp"}}, "projects": {"/tmp/x": {"allowedTools": []}}}"#
            case .codex: "model = \"gpt-5\"\n\n[mcp_servers.other]\ncommand = \"npx\"\nargs = [\"-y\", \"x\"]\n\n[projects.\"/tmp/x\"]\ntrust_level = \"trusted\"\n"
            }
            let url = connections.file(client)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: url)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        connections.refresh()
    }

    /// The agents' files, with the token hidden (`agentconfigs`).
    static func printConfigs() {
        let connections = AgentConnections.shared
        print("IKTEST agenthome \(connections.home.path)")
        for client in Client.allCases {
            let text = (try? String(contentsOf: connections.file(client), encoding: .utf8))?.replacingOccurrences(of: AgentCredentials.token, with: "<token>")
            print("IKTEST agentconfig \(client.rawValue) \(connections.status(client)) \(connections.errors[client] ?? "")\n\(text ?? "(no file)")")
        }
    }

    static func run(_ browser: BrowserWindowController) async {
        guard WebProfiles.isTestMode else { return }
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST agentconnections \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let state = browser.state, connections = AgentConnections.shared, real = connections.home
        connections.home = FileManager.default.temporaryDirectory.appending(path: "ikago-agent-checks-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: connections.home)
            connections.home = real
            state.browserPreferences.agentAccess = nil
            BrowserSecurity.shared.apply(state.browserPreferences)
            AgentServer.shared.update()
            print("IKTEST agentconnectionchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
        }
        state.browserPreferences.agentAccess = true
        BrowserSecurity.shared.apply(state.browserPreferences)
        AgentServer.shared.update()
        for _ in 0..<50 where AgentServer.shared.endpoint == nil { try? await Task.sleep(for: .milliseconds(50)) }
        guard let endpoint = AgentServer.shared.endpoint else { return check(false, "the agent server is listening") }

        func text(_ client: Client) -> String { (try? String(contentsOf: connections.file(client), encoding: .utf8)) ?? "" }
        func json(_ client: Client) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(text(client).utf8)) as? [String: Any]) ?? [:] }
        func servers(_ client: Client) -> [String: Any] { json(client)["mcpServers"] as? [String: Any] ?? [:] }
        func mode(_ client: Client) -> Int { ((try? FileManager.default.attributesOfItem(atPath: connections.file(client).path)[.posixPermissions]) as? NSNumber)?.intValue ?? 0 }

        // Nothing installed: nothing to connect.
        connections.refresh()
        check(Client.allCases.allSatisfy { connections.status($0) == .notInstalled }, "with no agent installed, none is offered")

        // Each agent is found by its folder, then connected with its own entry beside the person's.
        makeHome()
        check(Client.allCases.allSatisfy { connections.status($0) == .notConnected }, "installed agents show as not connected")
        let original = Dictionary(uniqueKeysWithValues: Client.allCases.map { ($0, text($0)) })
        try? FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: connections.file(.codex).path)
        for client in Client.allCases { connections.connect(client) }
        check(Client.allCases.allSatisfy { connections.status($0) == .connected } && connections.errors.isEmpty, "Connect connects all three")

        let claude = servers(.claude)["ikago"] as? [String: Any]
        check((claude?["command"] as? String)?.hasSuffix("/Contents/Helpers/ikago-mcp") == true
              && (claude?["env"] as? [String: String])?["IKAGO_URL"] == endpoint
              && (claude?["env"] as? [String: String])?["IKAGO_TOKEN"] == AgentCredentials.token, "Claude starts the bridge with the address and token")
        check(servers(.claude)["other"] != nil && json(.claude)["theme"] as? String == "dark", "Claude's other settings are kept")
        let code = servers(.claudeCode)["ikago"] as? [String: Any]
        check(code?["type"] as? String == "http" && code?["url"] as? String == endpoint
              && (code?["headers"] as? [String: String])?["Authorization"] == "Bearer " + AgentCredentials.token, "Claude Code gets an HTTP entry")
        check(servers(.claudeCode)["other"] != nil && json(.claudeCode)["numStartups"] as? Int == 7 && json(.claudeCode)["projects"] != nil,
              "Claude Code's other settings are kept")
        let toml = text(.codex)
        check(toml.contains("[mcp_servers.ikago]\nurl = \"\(endpoint)\"\nhttp_headers = { \"Authorization\" = \"Bearer \(AgentCredentials.token)\" }")
              && toml.contains("[mcp_servers.other]") && toml.contains("[projects.\"/tmp/x\"]") && toml.hasPrefix("model = \"gpt-5\""), "Codex gets its table beside the others")
        check(mode(.claude) == 0o600 && mode(.claudeCode) == 0o600 && mode(.codex) == 0o640, "files keep their permissions")
        check(connections.needsRestart == Set(Client.allCases), "each says it needs a restart")

        // Connecting again leaves one entry, and takes tables under it with it.
        connections.connect(.codex)
        check(text(.codex).components(separatedBy: "[mcp_servers.ikago]").count == 2, "connecting twice leaves one Codex table")
        try? Data((text(.codex) + "\n[mcp_servers.ikago.env]\nFOO = \"1\"\n\n[later]\nkept = true\n").utf8).write(to: connections.file(.codex))
        connections.connect(.codex)
        check(!text(.codex).contains("ikago.env") && text(.codex).contains("[later]\nkept = true") && text(.codex).components(separatedBy: "[mcp_servers.ikago]").count == 2,
              "tables under ikago are replaced and the next table is kept")
        try? Data(original[.codex]!.utf8).write(to: connections.file(.codex))
        connections.connect(.codex)

        // Reset Token: only the connected ones are brought up to date.
        connections.disconnect(.claudeCode)
        let untouched = text(.claudeCode)
        let old = AgentCredentials.token
        AgentCredentials.regenerate()
        connections.refresh()
        check(connections.status(.claude) == .outOfDate && connections.status(.codex) == .outOfDate, "a new token makes connected agents out of date")
        check(connections.status(.claudeCode) == .notConnected, "and an agent the person disconnected stays that way")
        connections.updateConnected()
        check(connections.status(.claude) == .connected && connections.status(.codex) == .connected, "updating brings them up to date")
        check(text(.claude).contains(AgentCredentials.token) && !text(.claude).contains(old) && !text(.codex).contains(old), "with the new token, the old one gone")
        check(text(.claudeCode) == untouched && connections.status(.claudeCode) == .notConnected, "an agent that wasn't connected is never written")

        // Disconnect removes only Ikago's entry.
        for client in Client.allCases { connections.disconnect(client) }
        check(Client.allCases.allSatisfy { connections.status($0) == .notConnected }, "Disconnect removes the entries")
        check(servers(.claude)["ikago"] == nil && servers(.claude)["other"] != nil && servers(.claudeCode)["ikago"] == nil && servers(.claudeCode)["other"] != nil,
              "and keeps the others in the JSON files")
        check(text(.codex) == original[.codex], "Codex's file is as it was before")

        // A file Ikago can't edit is refused and left alone.
        let broken = "{ \"mcpServers\": "
        try? Data(broken.utf8).write(to: connections.file(.claudeCode))
        connections.connect(.claudeCode)
        check(text(.claudeCode) == broken && connections.errors[.claudeCode]?.contains("valid JSON") == true && connections.status(.claudeCode) == .notConnected,
              "a file that isn't JSON is refused and left alone")
        let dotted = "[mcp_servers]\nikago = { url = \"http://example.test\" }\n"
        try? Data(dotted.utf8).write(to: connections.file(.codex))
        connections.connect(.codex)
        check(text(.codex) == dotted && connections.errors[.codex] != nil, "an entry Ikago can't edit in Codex's file is refused and left alone")
        check(connections.errors.values.allSatisfy { !$0.contains(AgentCredentials.token) }, "no message carries the token")
    }
}
#endif
