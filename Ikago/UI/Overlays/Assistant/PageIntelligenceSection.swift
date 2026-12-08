import SwiftUI

/// Settings ▸ General: the opt-in for the page assistant.
struct PageIntelligenceSection: View {
    let state: BrowserState
    var body: some View {
        PageSection(title: "Apple Intelligence", footer: "Reads text from the page you’re on, and tabs you add, only when you ask. Processing stays on this Mac.") {
            PageRow(title: "Page assistance", subtitle: "Chat about a page, or compare several tabs") {
                Toggle("Page assistance", isOn: Binding(get: { state.browserPreferences.pageIntelligence == true }, set: { state.browserPreferences.pageIntelligence = $0 }))
                    .labelsHidden().toggleStyle(.switch)
            }
            if let issue = FoundationAssistantModel.unavailable {
                PageDivider()
                PageRow(title: "Availability", subtitle: issue) { EmptyView() }
            }
        }
    }
}
