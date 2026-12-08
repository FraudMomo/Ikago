import SwiftUI

/// The conversation, its quick actions and the composer, in the panel beside the page and on the Assistant tab alike.
/// Over a frosted window (`translucent`) there is no card behind it, so the bubbles take the sidebar's ink.
struct AssistantChatView: View {
    let state: BrowserState
    let chat: AssistantChat
    weak var commands: BrowserCommands?
    var translucent = false
    /// A reading width for the Assistant tab; the panel takes its own.
    var maxWidth: CGFloat?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var colors: Palette { state.palette }
    private var unavailable: String? { chat.model.unavailable }
    private var tabs: [TabItem] { chat.contextTabs(in: state) }
    private var chipFill: Color { translucent ? colors.hover.opacity(1.6) : colors.hover.opacity(1.4) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        conversation
                        Color.clear.frame(height: 1).id("end")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.vertical, 8)
                }
                .frame(maxHeight: .infinity)
                .onChange(of: chat.messages.last?.text) { proxy.scrollTo("end") }
                .onChange(of: chat.messages.count) { proxy.scrollTo("end") }
            }
            if chat.messages.isEmpty, unavailable == nil { quickActions.padding(.horizontal, 10).padding(.bottom, 8) }
            composer.padding([.horizontal, .bottom], 12)
        }
        .frame(maxWidth: maxWidth ?? .infinity)
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .ikago, value: chat.messages.count)
        .onAppear { focused = unavailable == nil }
    }

    // MARK: Conversation

    @ViewBuilder private var conversation: some View {
        if chat.messages.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Chat with your tabs").font(.system(size: 19, weight: .semibold)).tracking(-0.3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(unavailable ?? "Ask about the page you’re reading, or add tabs to compare them. Pages are read only when you ask, and nothing leaves this Mac.")
                    .font(.system(size: 12.5)).lineSpacing(2).foregroundStyle(colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 12)
        } else {
            ForEach(chat.messages) { message in
                if message.role == .person { person(message) } else { answer(message) }
            }
            if chat.working, chat.messages.last?.role == .person {
                Label("Reading the pages…", systemImage: "lightbulb").font(.system(size: 12.5)).foregroundStyle(colors.secondary)
            }
        }
        if let issue = chat.issue { Text(issue).font(.system(size: 12.5)).foregroundStyle(colors.secondary).textSelection(.enabled) }
    }

    private func person(_ message: AssistantChat.Message) -> some View {
        Text(message.text).font(.system(size: 13.5))
            .foregroundStyle(translucent ? colors.text : colors.isDark ? Color.black : .white)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous).fill(translucent ? colors.selected : colors.text))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 40)
            .transition(.opacity)
    }

    private func answer(_ message: AssistantChat.Message) -> some View {
        let streaming = chat.working && message.id == chat.messages.last?.id
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkle").font(.system(size: 14, weight: .medium))
                .foregroundStyle(colors.text).frame(width: 18).padding(.top, 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                if message.text.isEmpty {
                    ProgressView().controlSize(.small).padding(.top, 2)
                } else {
                    Text(Self.rendered(message.text)).font(.system(size: 13.5)).lineSpacing(5).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(message.notes, id: \.self) { note in
                    Label(note, systemImage: "info.circle").font(.system(size: 11.5)).foregroundStyle(colors.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !message.sources.isEmpty { sources(message.sources) }
                if !message.text.isEmpty, !streaming {
                    iconButton("doc.on.doc", help: "Copy Answer") {
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(message.text, forType: .string)
                    }
                    .padding(.leading, -6)
                }
            }
        }
        .transition(.opacity)
    }

    private func sources(_ sources: [AssistantSource]) -> some View {
        OverflowScroll {
            HStack(spacing: 6) {
                ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
                    AssistantSourceLink(source: source, number: sources.count > 1 ? index + 1 : nil, colors: colors, fill: chipFill) {
                        if state.tab(source.tabID) != nil { withAnimation(.ikago) { state.select(source.tabID) } }
                        else { commands?.openInNewTab(source.url) }
                    }
                }
            }
        }
    }

    /// The answer's inline formatting, with any link the model wrote left as plain text.
    private static func rendered(_ text: String) -> AttributedString {
        guard var styled = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return AttributedString(text)
        }
        for run in styled.runs where run.link != nil { styled[run.range].link = nil }
        return styled
    }

    // MARK: Quick actions

    private var quickActions: some View {
        let ready = !tabs.isEmpty && !chat.working
        let several = tabs.count > 1
        return VStack(alignment: .leading, spacing: 2) {
            AssistantSuggestionRow(title: "Summarize", symbol: "text.alignleft", colors: colors) {
                send(several ? "Summarize each page in a sentence or two, then say how they compare." : "Summarize the page’s main points.")
            }
            .disabled(!ready)
            AssistantSuggestionRow(title: "Key points", symbol: "list.bullet", colors: colors) {
                send(several ? "List the key points of each page." : "What are the most important takeaways from this page?")
            }
            .disabled(!ready)
            AssistantSuggestionRow(title: "Ask…", symbol: "text.cursor", colors: colors) { focused = true }
        }
    }

    // MARK: Composer

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                OverflowScroll {
                    HStack(spacing: 6) {
                        ForEach(tabs, id: \.id) { tab in
                            AssistantTabChip(tab: tab, colors: colors, fill: chipFill) { commands?.loadTab(tab.id) } remove: { chat.remove(tab.id) }
                                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        }
                    }
                }
                AssistantTabPicker(state: state, chat: chat, colors: colors)
                Spacer(minLength: 0)
            }
            .animation(reduceMotion ? nil : .ikago, value: tabs.map(\.id))
            TextField(tabs.count > 1 ? "Ask about these tabs…" : "Ask about this page…", text: Binding(get: { chat.draft }, set: { chat.draft = $0 }), axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...5).onSubmit { send(chat.draft) }
                .focused($focused).disabled(unavailable != nil)
            HStack(spacing: 8) {
                Label("On this Mac", systemImage: "apple.intelligence").font(.system(size: 11, weight: .medium))
                    .foregroundStyle(colors.secondary)
                    .padding(.horizontal, 8).frame(height: 24)
                    .background(Capsule().strokeBorder(colors.separator.opacity(1.6), lineWidth: 0.5))
                Spacer()
                if chat.working {
                    sendButton(symbol: "stop.fill", enabled: true) { chat.cancel() }.help("Stop").accessibilityLabel("Stop")
                } else {
                    sendButton(symbol: "arrow.up", enabled: unavailable == nil && !tabs.isEmpty && !trimmedDraft.isEmpty) { send(chat.draft) }
                        .help("Send").accessibilityLabel("Send question")
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(colors.isDark ? Color.white.opacity(translucent ? 0.08 : 0.05) : Color.white.opacity(translucent ? 0.7 : 1)))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(colors.isDark ? Color.white.opacity(0.1) : Color.black.opacity(0.09), lineWidth: 0.5))
        .background { if !colors.isDark { CardShadow(shape: RoundedRectangle(cornerRadius: Radius.card, style: .continuous), color: .black.opacity(0.05), radius: 6, y: 2) } }
    }

    private var trimmedDraft: String { chat.draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func send(_ text: String) {
        guard let commands else { return }
        chat.send(text, state: state, reader: commands)
        if chat.working { chat.draft = "" }
    }

    private func sendButton(symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .foregroundStyle(enabled ? colors.inkInverse : colors.tertiary)
                .background(Circle().fill(enabled ? colors.ink : colors.hover.opacity(1.6)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).disabled(!enabled)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11)).frame(width: 26, height: 26).contentShape(Circle())
        }
        .buttonStyle(CircleHoverButtonStyle(colors: colors)).foregroundStyle(colors.secondary).help(help).accessibilityLabel(help)
    }
}

struct AssistantSuggestionRow: View {
    let title: String
    let symbol: String
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 12)).frame(width: 16).foregroundStyle(colors.secondary)
                Text(title).font(.system(size: 13))
                Spacer()
            }
            .padding(.horizontal, 8).frame(height: 32).contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(colors.hover.opacity(hovering ? 1.4 : 0)))
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
    }
}
