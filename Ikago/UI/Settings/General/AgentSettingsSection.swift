import AppKit
import SwiftUI

/// Settings ▸ Agents: let agents on this Mac drive Ikago through its MCP server, connect one in a click (or a copy), see
/// and stop the ones connected, choose what they may do, and what they did.
struct AgentSettingsSection: View {
    @Bindable var state: BrowserState
    private var server: AgentServer { .shared }
    private var activity: AgentActivity { .shared }
    private var connections: AgentConnections { .shared }
    @State private var copied: String?
    @State private var confirmingReset = false
    @State private var hovered: String?

    private var isOn: Bool { state.browserPreferences.agentAccess == true }

    var body: some View {
        PageSection(title: "Agent Access", footer: "Agents work in tabs of their own, and you can watch, pause or stop them on each tab. They never type passwords or card numbers, and never see them. Only apps on this Mac with Ikago’s token can connect.") {
            PageRow(title: "Allow agents", subtitle: accessSubtitle) {
                Toggle("Allow agents", isOn: Binding(get: { isOn }, set: { state.browserPreferences.agentAccess = $0 ? true : nil }))
                    .labelsHidden().toggleStyle(.switch)
            }
        }
        if isOn, let endpoint = server.endpoint {
            connect(endpoint)
            connectedAgents
            permissions
            AgentActivityCard()
        }
    }

    private var accessSubtitle: String {
        if isOn, let problem = server.problem { return problem }
        if isOn, server.endpoint == nil { return "Starting…" }
        return "Claude, Codex and other AI agents on this Mac can browse with Ikago"
    }

    // MARK: Connect

    /// An app Ikago connects in one click. Claude is one row for the Claude app and Claude Code together.
    private struct App: Identifiable {
        let name: String
        let brand: AgentIdentity.Brand
        let clients: [AgentConnections.Client]
        /// The names its agents give when they connect, so their tabs show on its row.
        let agents: Set<String>
        var id: String { name }

        static let all = [
            App(name: "Claude", brand: .claude, clients: [.claude, .claudeCode], agents: ["Claude", "Claude Code"]),
            App(name: "Codex", brand: .openai, clients: [.codex], agents: ["Codex"]),
        ]
        static var handled: Set<String> { all.reduce([]) { $0.union($1.agents) } }
    }

    private func connect(_ endpoint: String) -> some View {
        let apps = App.all.filter { app in app.clients.contains { connections.status($0) != .notInstalled } }
        return PageSection(title: "Connect an Agent", footer: "Connect adds Ikago to the app’s own settings. Apps read their settings when they start, so you may need to restart Claude or Codex after connecting.") {
            ForEach(apps) { app in
                appRow(app)
                PageDivider()
            }
            PageRow(title: apps.isEmpty ? "Connect an agent" : "Other agents", subtitle: "Copy the setup for Cursor, Gemini CLI, VS Code or any MCP client",
                    figure: AnyView(tile(.generic))) {
                copyMenu(endpoint, skipping: Set(apps.flatMap(\.clients).map(\.rawValue)))
            }
        }
        .task {
            connections.updateConnected()
            connections.refresh()
        }
        .confirmationDialog("Reset the agent token?", isPresented: $confirmingReset) {
            Button("Reset Token", role: .destructive) {
                activity.stopAll()
                AgentCredentials.regenerate()
                connections.updateConnected()
            }
        } message: {
            Text("Apps you connected here keep working. Any agent you set up by copying stops until you copy its setup again.")
        }
    }

    /// One app: Connect until every part of it that is installed is connected, then its state, with Disconnect on hover.
    private func appRow(_ app: App) -> some View {
        let installed = app.clients.filter { connections.status($0) != .notInstalled }
        let missing = installed.filter { connections.status($0) == .notConnected }
        let identities = activity.agents.map(\.identity).filter { app.agents.contains($0.name) }
        let driving = identities.reduce(0) { $0 + activity.tabs(of: $1).count }
        let subtitle: String = if let error = installed.lazy.compactMap({ connections.errors[$0] }).first {
            error
        } else if !missing.isEmpty {
            "Not connected"
        } else if driving > 0 {
            "Driving \(driving) \(driving == 1 ? "tab" : "tabs")"
        } else if let waiting = installed.first(where: { connections.needsRestart.contains($0) }) {
            waiting.restartNote
        } else {
            "Connected"
        }
        return PageRow(title: app.name, subtitle: subtitle, figure: AnyView(tile(app.brand))) {
            if !missing.isEmpty {
                Button("Connect") { missing.forEach(connections.connect) }.buttonStyle(SettingsButtonStyle(prominent: true))
            } else if driving > 0 {
                Button("Stop") { identities.forEach(activity.stop) }.buttonStyle(SettingsButtonStyle())
            } else {
                HStack(spacing: 8) {
                    if hovered == app.id {
                        Button("Disconnect") { installed.forEach(connections.disconnect) }.buttonStyle(SettingsButtonStyle())
                    }
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Connected")
                }
            }
        }
        .onHover { hovered = $0 ? app.id : (hovered == app.id ? nil : hovered) }
    }

    /// Every other way to connect, in one menu: each agent's setup, the address and token, and resetting the token.
    private func copyMenu(_ endpoint: String, skipping: Set<String>) -> some View {
        Menu(copied != nil ? "Copied" : "Copy Setup") {
            ForEach(AgentSetup.all.filter { !skipping.contains($0.id) }) { setup in
                Button(setup.identity.name) { copy(setup.text(endpoint, AgentCredentials.token), id: setup.id) }
            }
            Divider()
            Button("Address") { copy(endpoint, id: "address") }
            Button("Token") { copy(AgentCredentials.token, id: "token") }
            Divider()
            Button("Reset Token…") { confirmingReset = true }
        }
        .menuStyle(.button).buttonStyle(SettingsButtonStyle()).fixedSize()
    }

    // MARK: Connected

    /// Agents without a row above (Claude and Codex show theirs there).
    @ViewBuilder private var connectedAgents: some View {
        let others = activity.agents.filter { !App.handled.contains($0.identity.name) }
        if !others.isEmpty {
            PageSection(title: "Connected Agents", footer: "Agents that connected since Ikago started. An agent names itself, so a name here is what it says it is.") {
                ForEach(Array(others.enumerated()), id: \.element.identity) { index, entry in
                    if index > 0 { PageDivider() }
                    let driving = activity.tabs(of: entry.identity).count
                    PageRow(title: entry.identity.name,
                            subtitle: driving > 0 ? "Driving \(driving) \(driving == 1 ? "tab" : "tabs")"
                                : "Last active \(entry.seen.formatted(date: .omitted, time: .shortened))",
                            figure: AnyView(tile(entry.identity.brand))) {
                        if driving > 0 { Button("Stop") { activity.stop(entry.identity) }.buttonStyle(SettingsButtonStyle()) }
                    }
                }
            }
        }
    }

    // MARK: Permissions

    private var permissions: some View {
        PageSection(title: "What Agents May Do",
                    footer: "Consequential actions are buying, paying, sending, posting, deleting and booking, and anything that submits a payment form. Allow on a site lets agents act there without asking again until you stop them or quit Ikago.") {
            toggle("Ask before consequential actions", "Off: agents act without asking, as in an agent’s auto mode",
                   get: { $0.agentActsWithoutAsking != true }, set: { $0.agentActsWithoutAsking = $1 ? nil : true })
            if !activity.allowedSites.isEmpty {
                PageDivider()
                PageRow(title: "Allowed without asking", subtitle: activity.allowedSites.sorted().joined(separator: ", ")) {
                    Button("Ask Again") { for site in activity.allowedSites { activity.forget(site: site) } }.buttonStyle(SettingsButtonStyle())
                }
            }
            PageDivider()
            toggle("Use your open tabs", "Off: agents see and use only the tabs they open",
                   get: { $0.agentUsesOpenTabs == true }, set: { $0.agentUsesOpenTabs = $1 ? true : nil })
            PageDivider()
            toggle("Run scripts in pages", "Agents can run their own JavaScript in a page they drive",
                   get: { $0.agentAllowsScripts == true }, set: { $0.agentAllowsScripts = $1 ? true : nil })
        }
    }

    private func toggle(_ title: String, _ subtitle: String, get: @escaping (BrowserPreferences) -> Bool,
                        set: @escaping (inout BrowserPreferences, Bool) -> Void) -> some View {
        PageRow(title: title, subtitle: subtitle) {
            Toggle(title, isOn: Binding(get: { get(state.browserPreferences) }, set: { set(&state.browserPreferences, $0) }))
                .labelsHidden().toggleStyle(.switch)
        }
    }

    // MARK: Pieces

    /// An agent's mark on a small rounded tile, the same size on every row.
    private func tile(_ brand: AgentIdentity.Brand) -> some View {
        AgentLogo(brand: brand, size: 16)
            .frame(width: 28, height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
    }

    private func copy(_ text: String, id: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if copied == id { copied = nil } }
    }
}
