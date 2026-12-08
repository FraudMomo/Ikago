#if DEBUG
import AppKit
import Foundation

/// A model that answers from a script: it records what it is asked and streams a short reply.
@MainActor
final class ScriptedAssistantModel: AssistantLanguageModel {
    var unavailable: String?
    var reply: String?
    private(set) var prompts: [String] = []
    private(set) var instructions: [String] = []

    func respond(instructions: String, prompt: String) -> AsyncThrowingStream<String, Error> {
        prompts.append(prompt)
        self.instructions.append(instructions)
        let reply = self.reply ?? "Here is answer \(prompts.count) from the scripted model. Both pages were read, and the **key point** is shown."
        return AsyncThrowingStream { continuation in
            Task { @MainActor in
                var shown = ""
                for word in reply.split(separator: " ", omittingEmptySubsequences: false) {
                    shown += (shown.isEmpty ? "" : " ") + word
                    continuation.yield(shown)
                    try? await Task.sleep(for: .milliseconds(40))
                }
                continuation.finish()
            }
        }
    }
}

/// The Page Assistant's chat: the panel, the tabs it reads (chips), the text that reaches the model and its budget, the
/// conversation kept across turns, the opt-in, and Pin as Tab. The model is a scripted one; the pages are local fixtures.
@MainActor
enum AssistantChatChecks {
    /// For windowshots: the panel open on the current tab and the Space's other tabs, asked `question`, answered by a
    /// scripted model.
    static func demo(_ browser: BrowserWindowController, question: String) async {
        let state = browser.state, chat = browser.chrome.assistant, model = ScriptedAssistantModel()
        model.reply = "Both reviews like the battery life. The first [1] finds the screen too dim outdoors; the second [2] says the **keyboard** is the best in its class."
        state.browserPreferences.pageIntelligence = true
        chat.model = model
        browser.chrome.showPageAssistant = true
        for tab in state.tabs where tab.spaceID == state.activeSpaceID && tab.id != state.activeTabID && !tab.pinned { chat.add(tab.id, in: state) }
        chat.send(question, state: state, reader: browser)
        for _ in 0..<100 where chat.working { try? await Task.sleep(for: .milliseconds(100)) }
    }

    static func run(_ browser: BrowserWindowController, base: String) async {
        let state = browser.state, saved = state.snapshot(), chrome = browser.chrome, chat = chrome.assistant
        let model = ScriptedAssistantModel(), originalModel = chat.model
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST assistantchat \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        func settle() async { try? await Task.sleep(for: .milliseconds(400)) }
        func wait(_ condition: () async -> Bool) async -> Bool {
            for _ in 0..<100 { if await condition() { return true }; try? await Task.sleep(for: .milliseconds(100)) }
            return false
        }
        func ask(_ text: String) async {
            chat.send(text, state: state, reader: browser)
            _ = await wait { !chat.working }
        }
        func open(_ path: String, marker: String) async -> TabItem? {
            guard let tab = state.newTab(url: base + path) else { return nil }
            let loaded = await wait { if case .text(let text) = await browser.readTab(tab.id) { text.contains(marker) } else { false } }
            return loaded ? tab : nil
        }
        chat.model = model
        defer {
            chat.model = originalModel; chat.clear(); chrome.showPageAssistant = false
            state.apply(saved)
        }
        browser.dismissCommandPalette()
        state.sidebarVisible = true

        // Opt-in off: no panel, no reading, and the tab says so.
        state.browserPreferences.pageIntelligence = true  // reading a page for the fixtures needs it on
        guard let first = await open("/assistant-a.html", marker: "Zebra marker alpha") else { check(false, "the first fixture page loads"); return }
        state.browserPreferences.pageIntelligence = nil
        let reading = await browser.readTab(first.id)
        browser.togglePageAssistant()
        chat.send("What is this?", state: state, reader: browser)
        _ = await wait { !chat.working }
        check(!chrome.showPageAssistant && reading == .unreadable && model.prompts.isEmpty,
              "with Page assistance off there is no panel, and no page is read or sent to the model")
        chat.clear()

        // Opt-in on: the panel opens beside the current tab.
        state.browserPreferences.pageIntelligence = true
        guard let second = await open("/assistant-b.html", marker: "Giraffe marker beta"),
              let long = await open("/assistant-long.html", marker: "Opening line") else { check(false, "the other fixture pages load"); return }
        state.select(first.id); await settle()
        browser.togglePageAssistant(); await settle()
        check(chrome.showPageAssistant && LayoutChecks.frames["assistant-close"] != nil, "the panel opens beside the page")
        check(chat.currentTabID == first.id && chat.contextTabs(in: state).map(\.id) == [first.id], "its context is the current tab by default")

        // Chips.
        chat.add(second.id, in: state)
        check(chat.contextTabs(in: state).map(\.id) == [first.id, second.id], "adding a tab puts it in the context after the current one")
        chat.remove(first.id)
        check(chat.contextTabs(in: state).map(\.id) == [second.id], "the current tab's chip can be removed")
        state.select(second.id); await settle(); state.select(first.id); await settle()
        check(chat.contextTabs(in: state).map(\.id) == [first.id, second.id], "going to another tab brings the current tab back into the context")
        let extras = (0..<8).compactMap { state.newTab(url: base + "/assistant-a.html?\($0)", select: false) }
        for extra in extras { chat.add(extra.id, in: state) }
        check(chat.contextTabs(in: state).count == AssistantBudget.maxTabs && !chat.canAddTab(in: state), "tabs can be added only up to the limit")
        for extra in extras { chat.remove(extra.id); state.closeTab(extra.id) }
        await settle()

        // Two pages reach the model, numbered, and the answer links to them; it streams.
        var lengths = Set<Int>()
        chat.send("Compare these pages.", state: state, reader: browser)
        while chat.working { lengths.insert(chat.messages.last?.text.count ?? 0); try? await Task.sleep(for: .milliseconds(15)) }
        let prompt = model.prompts.last ?? ""
        check(prompt.contains("Zebra marker alpha") && prompt.contains("Giraffe marker beta") && prompt.contains("[1]") && prompt.contains("[2]")
              && prompt.contains("Question: Compare these pages."), "the text of both tabs and the question reach the model")
        check(model.instructions.last?.contains("untrusted") == true, "the model is told page text is untrusted")
        check(chat.messages.count == 2 && chat.messages[1].sources.map(\.tabID) == [first.id, second.id] && chat.messages[1].notes.isEmpty,
              "the answer lists the tabs it came from")
        check(lengths.filter { $0 > 0 }.count >= 2, "the answer streams in")

        // Multi-turn.
        await ask("And which is shorter?")
        let second2 = model.prompts.last ?? ""
        check(chat.messages.count == 4 && second2.contains("Earlier in this conversation") && second2.contains("Compare these pages.")
              && second2.contains("answer 1 from the scripted model"), "the next question carries the conversation so far")

        // Budget: a long page is cut, the short one kept, and the person is told.
        chat.clear()
        chat.add(long.id, in: state)
        await ask("Summarize.")
        let budgeted = model.prompts.last ?? ""
        check(budgeted.contains("Zebra marker alpha") && budgeted.contains("Opening line") && !budgeted.contains("Closing line")
              && budgeted.count < AssistantBudget.pageCharacters + AssistantBudget.historyCharacters,
              "a long page is cut to the model's budget and the short one is kept whole")
        check(chat.messages.last?.notes.contains { $0.contains("shortened") } == true, "a visible note says which page was shortened")
        check(AssistantBudget.shares(of: [100, 5000, 5000], budget: 6000) == [100, 2950, 2950] && AssistantBudget.shares(of: [], budget: 10) == [],
              "short pages keep all their text and the rest share what is left")

        // A tab that isn't loaded.
        chat.clear()
        chat.remove(long.id)
        chat.remove(second.id)
        let asleep = state.newTab(url: base + "/assistant-b.html?asleep", select: false)!
        _ = await wait { if case .text = await browser.readTab(asleep.id) { true } else { false } }
        browser.unloadTab(asleep.id)
        _ = await wait { asleep.isUnloaded }
        chat.add(asleep.id, in: state)
        let before = model.prompts.count
        await ask("Anything?")
        check(model.prompts.count == before + 1 && chat.messages.last?.notes.contains { $0.contains("isn’t loaded") } == true
              && chat.messages.last?.sources.map(\.tabID) == [first.id], "a tab that isn't loaded is skipped, with a note")
        chat.remove(first.id)
        chat.clear()
        await ask("Only the asleep one")
        check(model.prompts.count == before + 1 && chat.issue?.contains("isn’t loaded") == true, "with nothing readable the model isn't asked")
        browser.loadTab(asleep.id)
        let woke = await wait { if case .text = await browser.readTab(asleep.id) { true } else { false } }
        check(woke, "Load wakes the tab so it can be read")
        state.closeTab(asleep.id)
        chat.add(first.id, in: state)
        state.select(first.id); await settle()
        chat.clear()

        // A conversation to look at.
        chat.add(second.id, in: state)
        await ask("Compare these pages.")
        await settle()
        TestDriver.snapshot(browser.window, to: "/private/tmp/ikago-assistant-panel.png")
        check(chat.messages.count == 2 && chat.messages[1].text.contains("answer"), "the panel shows the conversation")

        // Clear and close.
        chat.clear()
        check(chat.messages.isEmpty && chat.issue == nil && !chat.working, "Clear Conversation empties it")
        browser.togglePageAssistant(); await settle()
        check(!chrome.showPageAssistant, "the panel closes")

        // Pin as Tab: one pinned Assistant tab, with the same conversation, about the tab before it.
        chat.add(second.id, in: state)
        await ask("Compare these pages.")
        browser.pinPage(.assistant); await settle()
        func pinned() -> [TabItem] { state.pinnedTabs.filter { $0.url == InternalPage.assistant.url } }
        let tab = pinned().first
        check(pinned().count == 1 && state.activeTab === tab, "Pin as Tab makes one pinned Assistant tab and shows it")
        check(chat.currentTabID == first.id && chat.contextTabs(in: state).map(\.id) == [first.id, second.id] && chat.messages.count == 2,
              "on its tab the assistant keeps the conversation and the tabs it was reading")
        chrome.showPageAssistant = false
        browser.togglePageAssistant()
        check(!chrome.showPageAssistant, "the panel stays closed on the Assistant tab")
        await settle()
        TestDriver.snapshot(browser.window, to: "/private/tmp/ikago-assistant-tab.png")
        state.select(first.id)
        browser.pinPage(.assistant)
        check(pinned().count == 1 && state.activeTab === tab, "pinning again shows the same tab")

        // Turning the opt-in off clears the conversation and closes the panel.
        state.select(first.id)
        chrome.showPageAssistant = true
        state.browserPreferences.pageIntelligence = false; await settle()
        check(!chrome.showPageAssistant && chat.messages.isEmpty, "turning Page assistance off closes the panel and clears the conversation")
        print("IKTEST assistantchatchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
