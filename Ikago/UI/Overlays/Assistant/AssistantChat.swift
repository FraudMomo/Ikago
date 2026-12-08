import Foundation
import Observation

/// One conversation with the assistant, kept in memory for the window (never saved): the panel beside the page and the
/// pinned ikago://assistant tab show the same one. Its context is the tab the person is on and any tabs they add; the
/// tabs are read, in the page's isolated world, only when a question is sent.
@MainActor @Observable
final class AssistantChat {
    struct Message: Identifiable, Equatable {
        enum Role { case person, assistant }
        let id = UUID()
        let role: Role
        var text: String
        /// An answer's tabs, and what was left out of what it read.
        var sources: [AssistantSource] = []
        var notes: [String] = []
    }

    private(set) var messages: [Message] = []
    var draft = ""
    private(set) var issue: String?
    private(set) var working = false
    /// The tab the person was last on, never the assistant's own page: what a question is about unless they take it out.
    private(set) var currentTabID: String?
    private(set) var includesCurrent = true
    private(set) var addedTabIDs: [String] = []
    @ObservationIgnored var model: any AssistantLanguageModel = FoundationAssistantModel()
    @ObservationIgnored private var task: Task<Void, Never>?

    // MARK: Context

    /// Follows the tab in front, but not the assistant's own page. A tab taken out of the context comes back in when the
    /// person goes to another.
    func follow(_ tab: TabItem?) {
        guard let tab, AddressResolver.isWebURL(tab.url), tab.id != currentTabID else { return }
        currentTabID = tab.id
        includesCurrent = true
    }

    /// The tabs a question reads: the current one, then the ones added, that are still open web pages.
    func contextTabs(in state: BrowserState) -> [TabItem] {
        var seen = Set<String>()
        return ((includesCurrent ? [currentTabID].compactMap { $0 } : []) + addedTabIDs)
            .compactMap { seen.insert($0).inserted ? state.tab($0) : nil }
            .filter { AddressResolver.isWebURL($0.url) }
    }

    func canAddTab(in state: BrowserState) -> Bool { contextTabs(in: state).count < AssistantBudget.maxTabs }

    func add(_ id: String, in state: BrowserState) {
        guard canAddTab(in: state) else { return }
        if id == currentTabID { includesCurrent = true } else if !addedTabIDs.contains(id) { addedTabIDs.append(id) }
    }

    func remove(_ id: String) {
        if id == currentTabID { includesCurrent = false }
        addedTabIDs.removeAll { $0 == id }
    }

    // MARK: Conversation

    func send(_ text: String, state: BrowserState, reader: any AssistantTabReading) {
        let question = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(AssistantBudget.questionCharacters))
        guard !working, !question.isEmpty else { return }
        if let unavailable = model.unavailable { issue = unavailable; return }
        let sources = contextTabs(in: state).map { AssistantSource(tabID: $0.id, title: $0.displayTitle, url: $0.url) }
        guard !sources.isEmpty else { issue = "Open a web page, or add tabs, to ask about."; return }
        let history = messages
        messages.append(Message(role: .person, text: question))
        issue = nil
        working = true
        task = Task { [weak self, weak reader] in
            var readings: [TabReading] = []
            for source in sources { readings.append(await reader?.readTab(source.tabID) ?? .unreadable) }
            guard let self, !Task.isCancelled else { return }
            let prompt = AssistantPrompt.make(question: question, sources: sources, readings: readings, history: history)
            guard !prompt.sources.isEmpty else { return finish(issue: prompt.notes.joined(separator: " ")) }
            let answer = Message(role: .assistant, text: "", sources: prompt.sources, notes: prompt.notes)
            messages.append(answer)
            do {
                for try await partial in model.respond(instructions: prompt.instructions, prompt: prompt.prompt) {
                    guard !Task.isCancelled else { return }
                    if let index = messages.firstIndex(where: { $0.id == answer.id }) { messages[index].text = partial }
                }
                guard !Task.isCancelled else { return }
                finish(issue: messages.first { $0.id == answer.id }?.text.isEmpty == true ? "The model gave no answer." : nil, dropping: answer.id)
            } catch {
                if !Task.isCancelled { finish(issue: error.localizedDescription, dropping: answer.id) }
            }
        }
    }

    /// Stops the question in progress; what was written so far stays.
    func cancel() {
        task?.cancel()
        task = nil
        working = false
    }

    func clear() {
        cancel()
        messages = []
        issue = nil
        draft = ""
    }

    /// Ends the question: an answer with no text is not kept.
    private func finish(issue: String?, dropping id: UUID? = nil) {
        self.issue = issue
        if let id { messages.removeAll { $0.id == id && $0.text.isEmpty } }
        working = false
        task = nil
    }
}
