import Foundation

// ikago-mcp: lets an MCP client that only starts local programs (the Claude app) use Ikago's agent server.
//
// It speaks MCP over stdio, one JSON-RPC message per line, and passes each message to Ikago's server over HTTP on this
// Mac (`IKAGO_URL`, with `IKAGO_TOKEN` as the bearer token), writing each reply as one line. Ikago starts nothing
// here: when the server isn't reachable the client gets a JSON-RPC error that says why. Only stderr gets diagnostics,
// and never the token.

signal(SIGPIPE, SIG_IGN)

/// Replies go to stdout one whole line at a time, never mixed.
actor Output {
    func line(_ data: Data) {
        try? FileHandle.standardOutput.write(contentsOf: data + Data("\n".utf8))
    }
}

/// The server's session id, learned from the initialize reply.
actor Session {
    private(set) var id: String?
    func learn(_ id: String?) { if let id { self.id = id } }
}

struct Bridge: Sendable {
    let endpoint: URL
    let token: String?
    let output = Output()
    let session = Session()
    let http: URLSession

    static let notRunning = "Ikago isn't running, or agent access is off (Ikago ▸ Settings ▸ Agents)."
    static let tokenChanged = "Ikago's agent token changed. Connect again in Ikago ▸ Settings ▸ Agents."

    init(endpoint: URL, token: String?) {
        self.endpoint = endpoint
        self.token = token
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]  // Ikago is on this Mac: never through a proxy
        configuration.timeoutIntervalForRequest = 3600  // a tool may wait for the person to answer
        configuration.timeoutIntervalForResource = 3600
        http = URLSession(configuration: configuration)
    }

    /// Passes one line on and writes what comes back; a failure becomes an error for each request in it.
    func forward(_ line: Data) async {
        guard let token, !token.isEmpty else { return await fail(line, Self.tokenChanged) }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = line
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let id = await session.id { request.setValue(id, forHTTPHeaderField: "Mcp-Session-Id") }
        do {
            let (body, response) = try await http.data(for: request)
            guard let response = response as? HTTPURLResponse else { return await fail(line, "Ikago sent an answer that isn't HTTP.") }
            switch response.statusCode {
            case 200:
                await session.learn(response.value(forHTTPHeaderField: "Mcp-Session-Id"))
                let streamed = response.value(forHTTPHeaderField: "Content-Type")?.contains("text/event-stream") == true
                for message in streamed ? Self.events(in: body) : [body] { await write(message) }
            case 202: break
            case 401: await fail(line, Self.tokenChanged)
            default: await fail(line, "Ikago answered with an error (HTTP \(response.statusCode)).")
            }
        } catch let error as URLError where [.cannotConnectToHost, .cannotFindHost, .networkConnectionLost].contains(error.code) {
            await fail(line, Self.notRunning)
        } catch {
            warn("request failed: \((error as? URLError)?.code.rawValue ?? 0)")
            await fail(line, "Couldn't reach Ikago.")
        }
    }

    /// The agent is gone (its client closed our input, or stopped us): ends the session, so Ikago knows it is done and
    /// need not wait for it to fall quiet. Nothing to end when the handshake never happened.
    func end() async {
        guard let token, !token.isEmpty, let id = await session.id else { return }
        var request = URLRequest(url: endpoint, timeoutInterval: 3)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(id, forHTTPHeaderField: "Mcp-Session-Id")
        _ = try? await http.data(for: request)
    }

    /// One reply as one line: whitespace trimmed, and a body spread over several lines made compact.
    private func write(_ body: Data) async {
        var text = String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if text.contains("\n"), let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)),
           let compact = try? JSONSerialization.data(withJSONObject: object) {
            text = String(decoding: compact, as: UTF8.self)
        }
        await output.line(Data(text.utf8))
    }

    /// The `data:` payloads of a server-sent event stream.
    private static func events(in body: Data) -> [Data] {
        String(decoding: body, as: UTF8.self).split(whereSeparator: \.isNewline).compactMap { line in
            line.hasPrefix("data:") ? Data(line.dropFirst(5).trimmingCharacters(in: .whitespaces).utf8) : nil
        }
    }

    /// An error reply for every request in the line. Notifications and replies to the server get none.
    private func fail(_ line: Data, _ message: String) async {
        guard let object = try? JSONSerialization.jsonObject(with: line) else { return }
        for case let entry as [String: Any] in (object as? [Any]) ?? [object] where entry["method"] != nil {
            guard let id = entry["id"], !(id is NSNull) else { continue }
            let reply: [String: Any] = ["jsonrpc": "2.0", "id": id, "error": ["code": -32000, "message": message]]
            if let data = try? JSONSerialization.data(withJSONObject: reply) { await output.line(data) }
        }
    }
}

func warn(_ message: String) {
    try? FileHandle.standardError.write(contentsOf: Data("ikago-mcp: \(message)\n".utf8))
}

/// Whether a line is the initialize request: every later message needs the session it opens.
func isInitialize(_ line: Data) -> Bool {
    (try? JSONSerialization.jsonObject(with: line) as? [String: Any])?["method"] as? String == "initialize"
}

let environment = ProcessInfo.processInfo.environment
guard let endpoint = URL(string: environment["IKAGO_URL"] ?? "http://127.0.0.1:47811/mcp") else {
    warn("IKAGO_URL isn't a web address.")
    exit(2)
}
let bridge = Bridge(endpoint: endpoint, token: environment["IKAGO_TOKEN"])

// A client that stops the bridge instead of closing its input still ends the session.
signal(SIGTERM, SIG_IGN)
let stopped = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
stopped.setEventHandler { Task { await bridge.end(); exit(0) } }
stopped.resume()

// Messages go out together, so a long tool call never holds up a ping or a cancel. Only initialize is waited for.
await withTaskGroup(of: Void.self) { group in
    do {
        for try await text in FileHandle.standardInput.bytes.lines {
            let line = Data(text.utf8)
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if isInitialize(line) {
                await bridge.forward(line)
            } else {
                group.addTask { await bridge.forward(line) }
            }
        }
    } catch {
        warn("couldn't read the client's messages.")
    }
    await group.waitForAll()
}
await bridge.end()
