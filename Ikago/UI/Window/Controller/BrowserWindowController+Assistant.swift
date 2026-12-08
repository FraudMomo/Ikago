import SwiftUI

// MARK: - Page assistant
extension BrowserWindowController {
    var assistant: AssistantChat { chrome.assistant }

    /// The panel beside the page. The pinned Assistant tab is the assistant already, so there it does nothing.
    func togglePageAssistant() {
        guard state.browserPreferences.pageIntelligence == true else { chrome.showPageAssistant = false; return }
        guard state.activeTab.flatMap({ InternalPage(url: $0.url) }) != .assistant else { return }
        withAnimation(.ikago) { chrome.showPageAssistant.toggle() }
    }
    @objc func askThisPage(_ sender: Any?) { togglePageAssistant() }
}

/// Reading a tab for the assistant: its main text, in the engine's isolated world, with no form values.
extension BrowserWindowController: AssistantTabReading {
    private static let readScript = "return (document.querySelector('article') || document.querySelector('main') || document.body)?.innerText.slice(0, 20000) || ''"

    func readTab(_ id: String) async -> TabReading {
        guard state.browserPreferences.pageIntelligence == true, let tab = state.tab(id), AddressResolver.isWebURL(tab.url) else { return .unreadable }
        guard let controller = content.controller(for: id), let page = controller.page, !tab.isHibernating else { return .needsLoading }
        for _ in 0..<50 where tab.isLoading { try? await Task.sleep(for: .milliseconds(100)) }  // a page just woken is read once it has loaded
        let address = page.currentURL
        guard let text = try? await page.callAsync(Self.readScript) as? String, controller.page === page, page.currentURL == address else { return .unreadable }
        return text.isEmpty ? .unreadable : .text(text)
    }

    func loadTab(_ id: String) {
        guard let tab = state.tab(id), AddressResolver.isWebURL(tab.url), let controller = content.ensureController(for: tab) else { return }
        tab.isHibernating = false
        controller.startIfNeeded()
    }
}
