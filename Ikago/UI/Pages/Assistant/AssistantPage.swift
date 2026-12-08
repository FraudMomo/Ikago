import SwiftUI

/// ikago://assistant: the assistant's conversation as a tab, which can be pinned. It talks about the tab you were on
/// before it, and any you add, like the panel beside the page does.
struct AssistantPage: View {
    let state: BrowserState
    weak var commands: BrowserCommands?

    var body: some View {
        let colors = state.palette
        Group {
            if state.browserPreferences.pageIntelligence == true, let commands {
                VStack(spacing: 0) {
                    header(commands.assistant, colors)
                    AssistantChatView(state: state, chat: commands.assistant, commands: commands, maxWidth: 720)
                }
            } else {
                off(colors)
            }
        }
        .foregroundStyle(colors.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(colors.pageBackground)
    }

    private func header(_ chat: AssistantChat, _ colors: Palette) -> some View {
        HStack {
            Text("Assistant").font(.system(size: 26, weight: .semibold))
            Spacer()
            Button { chat.clear() } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 14, weight: .medium)).frame(width: 30, height: 30).contentShape(Circle())
            }
            .buttonStyle(CircleHoverButtonStyle(colors: colors)).foregroundStyle(colors.secondary)
            .help("Clear Conversation").accessibilityLabel("Clear Conversation")
            .disabled(chat.messages.isEmpty && chat.draft.isEmpty)
        }
        .frame(maxWidth: 720 - 36).padding(.horizontal, 18).padding(.top, 30).padding(.bottom, 6)
        .frame(maxWidth: .infinity)
    }

    private func off(_ colors: Palette) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles").font(.system(size: 28)).foregroundStyle(colors.secondary).accessibilityHidden(true)
            Text("Page assistance is off").font(.system(size: 17, weight: .semibold))
            Text("Turn it on in Settings to chat about a page, or compare several tabs. Pages are read only when you ask, and nothing leaves this Mac.")
                .font(.system(size: 12.5)).foregroundStyle(colors.secondary).multilineTextAlignment(.center).frame(maxWidth: 360)
            Button("Open Settings") { state.settingsCategory = .general; commands?.openPage(.settings) }
                .controlSize(.regular).padding(.top, 4).help("Open Settings to turn on Page assistance")
        }
    }
}
