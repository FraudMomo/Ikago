import AppKit
import Observation
import SwiftUI

/// What agents are doing, for the person to see and steer: the tabs an agent drives, what it is doing in each, Pause and
/// Stop, approvals for actions that spend money, send or delete, and a log. The UI reads it (`AgentBar`, the agent badge on
/// tab icons, `AgentPill`, Settings ▸ Agents); the MCP tools (`AgentTools`) wait on it before every action.
@MainActor @Observable
final class AgentActivity {
    static let shared = AgentActivity()

    struct TabState: Equatable {
        /// What the agent is doing now ("Clicking “Add to cart”"), or nil while it waits.
        var status: String?
        var paused = false
        var working = false
        /// Who drives it, for its badge and bar.
        var agent = AgentIdentity.unknown
    }

    struct Approval: Equatable, Identifiable {
        let id = UUID()
        let tabID: String
        let action: String
        /// The site it would happen on ("example.com"), for Allow on This Site.
        let site: String
    }

    enum Answer { case deny, once, site }

    struct Entry: Identifiable, Equatable {
        let id = UUID()
        let date = Date()
        let agent: AgentIdentity
        let text: String
        var failed = false
    }

    private(set) var tabs: [String: TabState] = [:]
    private(set) var approvals: [Approval] = []
    private(set) var log: [Entry] = []
    /// The agents that connected since Ikago started, most recent first, with when each last did something.
    private(set) var agents: [(identity: AgentIdentity, seen: Date)] = []
    /// The most recent agent, for a request that names no session.
    var client: AgentIdentity? { agents.first?.identity }
    /// The agent making the current request (`AgentServer` sets it from the MCP session).
    @TaskLocal static var current: AgentIdentity?
    private var acting: AgentIdentity { Self.current ?? client ?? .unknown }
    /// Sites where the person let agents act without asking, until they stop all agents or quit Ikago.
    private(set) var allowedSites: Set<String> = []
    @ObservationIgnored private var waiting: [UUID: CheckedContinuation<Bool, Never>] = [:]
    @ObservationIgnored private var resumers: [String: [CheckedContinuation<Void, Never>]] = [:]

    // MARK: Resting and done

    /// How long an agent that drives tabs can go without a request before it rests: its cards (the bar over its tab and
    /// the status chip) go away until it does something again, or something needs the person. A var so checks can
    /// shorten it.
    static var restAfter = Duration.seconds(20)
    /// How long it can go without a request before it is done: its tabs are released and its group fades out
    /// (`AgentWindDown`). Its session ending (`finish`) is done at once.
    static var doneAfter = Duration.seconds(300)

    /// The agents resting now: connected, quiet for `restAfter`, and with nothing in flight.
    private(set) var resting: Set<AgentIdentity> = []
    @ObservationIgnored private var quiet: [AgentIdentity: Task<Void, Never>] = [:]
    /// Requests being answered, per agent: a long one (a page that settles, a person who is asked) isn't quiet.
    @ObservationIgnored private var inFlight: [AgentIdentity: Int] = [:]

    func drives(_ tabID: String) -> Bool { tabs[tabID] != nil }
    func owns(_ tabID: String) -> Bool { ownedTabs[tabID] != nil }
    func canReuse(_ tabID: String) -> Bool { ownedTabs[tabID] != nil }
    var isActive: Bool { !tabs.isEmpty }
    /// An agent drives a tab of this window.
    func isDriving(in state: BrowserState) -> Bool { tabs.keys.contains { state.tab($0) != nil } }

    func adopt(_ tabID: String, owned: Bool = false) {
        if tabs[tabID] == nil { tabs[tabID] = TabState(agent: acting) }
        if owned { ownedTabs[tabID] = acting }
        touch(acting)
        AgentWindDown.noteAdopted(tabID)
    }

    func connected(_ identity: AgentIdentity) {
        agents.removeAll { $0.identity == identity }
        agents.insert((identity, Date()), at: 0)
        touch(identity)
    }

    /// A request from an agent started (the server calls this for every MCP message of a session): it is not resting,
    /// and is not done while the request is open. Returns who the request is for, to pass to `requestEnded`.
    func requestStarted(_ identity: AgentIdentity?) -> AgentIdentity {
        let who = identity ?? client ?? .unknown
        inFlight[who, default: 0] += 1
        touch(who)
        return who
    }

    func requestEnded(_ who: AgentIdentity) {
        inFlight[who] = (inFlight[who] ?? 1) > 1 ? (inFlight[who] ?? 1) - 1 : nil
        touch(who)
    }

    /// The agent did something: its cards come back at once, and it has `restAfter` before they go again.
    private func touch(_ identity: AgentIdentity) {
        if let index = agents.firstIndex(where: { $0.identity == identity }) { agents[index].seen = Date() }
        if resting.contains(identity) { Self.animate { resting.remove(identity) } }
        quiet[identity]?.cancel()
        quiet[identity] = Task { [weak self] in
            try? await Task.sleep(for: Self.restAfter)
            guard !Task.isCancelled, let self, self.inFlight[identity] == nil else { return }
            Self.animate { self.resting.insert(identity) }
            // Quiet for good means done, unless the person holds the agent (paused, or asked to allow something).
            var remaining = Self.doneAfter - Self.restAfter
            while true {
                try? await Task.sleep(for: max(remaining, .zero))
                guard !Task.isCancelled else { return }
                if !self.isHeld(identity) { break }
                remaining = Self.doneAfter
            }
            self.finish(identity)
        }
    }

    /// The person is deciding about this agent: one of its tabs is paused or has an approval waiting.
    private func isHeld(_ identity: AgentIdentity) -> Bool {
        tabs.contains { $0.value.agent == identity && ($0.value.paused || approval(for: $0.key) != nil) }
    }

    /// Whether the cards on this tab give way: its agent rests, and the person isn't holding it or being asked.
    func isResting(_ tabID: String) -> Bool {
        guard let state = tabs[tabID], resting.contains(state.agent), !state.paused else { return false }
        return approval(for: tabID) == nil
    }

    /// Every tab an agent drives in this window rests (and at least one is driven).
    func allResting(in state: BrowserState) -> Bool {
        let driven = state.tabs.map(\.id).filter { tabs[$0] != nil }
        return !driven.isEmpty && driven.allSatisfy(isResting)
    }

    /// An agent is using one of these tabs now: it drives it, isn't resting (it did something in the last `restAfter`, or
    /// something is open), and the person hasn't paused it. The Agents group glows while this holds.
    func isUsing(_ members: [TabItem]) -> Bool {
        members.contains { tabs[$0.id].map { !$0.paused } == true && !isResting($0.id) }
    }

    /// An agent is done: it said so (`done`), its session ended, or it sent nothing for `doneAfter`. Its tabs are released (not "stopped by
    /// you": the person took nothing back), what it still waits to be allowed is denied, and each window's Agents group
    /// may fade out (`AgentWindDown`).
    func finish(_ identity: AgentIdentity) {
        quiet.removeValue(forKey: identity)?.cancel()
        Self.animate { _ = resting.remove(identity) }
        let released = tabs(of: identity)
        for id in released {
            tabs[id] = nil
            resumers.removeValue(forKey: id)?.forEach { $0.resume() }
            for approval in approvals where approval.tabID == id { answer(approval.id, allow: false) }
        }
        guard !released.isEmpty else { return }
        append(identity, "Finished")
        AgentWindDown.released(released)
    }

    /// The agent making this request says it is finished (the `done` tool): the same as its session ending, except the
    /// session stays, so its next tool call starts a new run.
    func finishActing() { finish(acting) }

    /// A change the person sees as a card coming or going: quick, and none with Reduce Motion.
    static func animate(_ change: () -> Void) {
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .ikago, change)
    }

    /// The tabs one agent drives.
    func tabs(of identity: AgentIdentity) -> [String] { tabs.filter { $0.value.agent == identity }.map(\.key).sorted() }

    /// Stops one agent everywhere it drives.
    func stop(_ identity: AgentIdentity) { for id in tabs(of: identity) { stop(id) } }

    /// An action starting on a tab: shown in its bar, and in the log.
    func begin(_ tabID: String?, _ status: String) {
        if let tabID, tabs[tabID] != nil { tabs[tabID]?.status = status; tabs[tabID]?.working = true }
        record(status)
        touch(acting)
    }

    func end(_ tabID: String?) {
        guard let tabID, tabs[tabID] != nil else { return }
        tabs[tabID]?.working = false
        touch(acting)
    }

    func record(_ text: String, failed: Bool = false) { append(acting, text, failed: failed) }

    private func append(_ agent: AgentIdentity, _ text: String, failed: Bool = false) {
        if let index = agents.firstIndex(where: { $0.identity == agent }) { agents[index].seen = Date() }
        log.insert(Entry(agent: agent, text: text, failed: failed), at: 0)
        if log.count > 200 { log.removeLast(log.count - 200) }
    }

    /// Clears the log from a moment on, or all of it.
    func clearLog(since: Date?) {
        if let since { log.removeAll { $0.date >= since } } else { log.removeAll() }
    }

    // MARK: Pause and stop

    func setPaused(_ tabID: String, _ paused: Bool) {
        guard tabs[tabID] != nil else { return }
        tabs[tabID]?.paused = paused
        if !paused {
            resumers.removeValue(forKey: tabID)?.forEach { $0.resume() }
            if let agent = tabs[tabID]?.agent { touch(agent) }
        }
    }

    /// Waits while the person has the tab paused. Returns false once they stopped the agent there.
    func waitIfPaused(_ tabID: String) async -> Bool {
        while let state = tabs[tabID], state.paused {
            await withCheckedContinuation { resumers[tabID, default: []].append($0) }
        }
        return tabs[tabID] != nil
    }

    /// Tabs that belong to the Agents workflow (`tab_open`), kept after `done` so the agent can reuse them later.
    private(set) var ownedTabs: [String: AgentIdentity] = [:]

    /// The person takes the tab back: the agent can't act there again unless it opens it anew.
    func stop(_ tabID: String) {
        tabs[tabID] = nil
        ownedTabs[tabID] = nil
        resumers.removeValue(forKey: tabID)?.forEach { $0.resume() }
        for approval in approvals where approval.tabID == tabID { answer(approval.id, allow: false) }
        record("Stopped by you")
    }

    func stopAll() {
        for id in Array(tabs.keys) { stop(id) }
        ownedTabs = [:]
        allowedSites = []
        quiet.values.forEach { $0.cancel() }
        quiet = [:]
        resting = []
    }

    func closed(_ tabID: String) {
        ownedTabs[tabID] = nil
        guard tabs[tabID] != nil else { return }
        tabs[tabID] = nil
        resumers.removeValue(forKey: tabID)?.forEach { $0.resume() }
    }

    // MARK: Approvals

    /// The site an approval covers: the registrable domain, so "Allow on shop.example.com" covers its checkout pages.
    static func site(of host: String) -> String {
        let host = host.lowercased().hasPrefix("www.") ? String(host.lowercased().dropFirst(4)) : host.lowercased()
        let domain = PublicSuffix.registrableDomain(host)
        return domain.isEmpty ? host : domain
    }

    /// Whether a consequential action may go ahead: at once when the person lets agents act without asking or allowed
    /// it on this site; otherwise they're asked in the tab's bar. Denied if they don't answer within two minutes.
    func approve(_ tabID: String, action: String, host: String) async -> Bool {
        let site = Self.site(of: host)
        if BrowserSecurity.shared.preferences.agentActsWithoutAsking == true {
            record("Did without asking: \(action)")
            return true
        }
        if !site.isEmpty, allowedSites.contains(site) {
            record("Allowed on \(site): \(action)")
            return true
        }
        let approval = Approval(tabID: tabID, action: action, site: site)
        approvals.append(approval)
        record("Asked you to allow: \(action)")
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(120))
            self?.answer(approval.id, .deny)
        }
        defer { timeout.cancel() }
        return await withCheckedContinuation { waiting[approval.id] = $0 }
    }

    func answer(_ id: UUID, allow: Bool) { answer(id, allow ? .once : .deny) }

    func answer(_ id: UUID, _ answer: Answer) {
        guard let approval = approvals.first(where: { $0.id == id }) else { return }
        approvals.removeAll { $0.id == id }
        if answer == .site, !approval.site.isEmpty { allowedSites.insert(approval.site) }
        guard let waiter = waiting.removeValue(forKey: id) else { return }
        waiter.resume(returning: answer != .deny)
        switch answer {
        case .deny: record("Not allowed", failed: true)
        case .once: record("You allowed it")
        case .site: record("You allowed agents on \(approval.site) until you stop them")
        }
        // Other actions waiting on the same site go ahead too.
        if answer == .site {
            for other in approvals where other.site == approval.site { self.answer(other.id, .once) }
        }
    }

    /// Takes a site off the list of those where agents act without asking.
    func forget(site: String) { allowedSites.remove(site) }

    func approval(for tabID: String) -> Approval? { approvals.first { $0.tabID == tabID } }
}
