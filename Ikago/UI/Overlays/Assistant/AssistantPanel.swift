import SwiftUI

/// Beside the page, the page's own height: a header, the conversation (`AssistantChatView`) and its composer. Over a solid
/// window it is its own island card; with the translucent sidebar it has no card and sits on the frosted window like the
/// sidebar. Drag its leading edge to resize it. Answers run on this Mac (Apple Foundation Models).
struct AssistantPanel: View {
    let state: BrowserState
    let chrome: ChromeModel
    weak var commands: BrowserCommands?
    /// The most the window leaves it.
    let maxWidth: CGFloat
    @State private var dragStart: CGFloat?

    static let defaultWidth: CGFloat = 380
    static let minWidth: CGFloat = 300
    static let maxWidth: CGFloat = 640
    /// The window itself is frosted with the translucent sidebar (`WindowBackgroundView`).
    private var translucent: Bool {
        state.browserPreferences.translucentSidebar == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }
    private var colors: Palette { state.palette }
    private var chat: AssistantChat { chrome.assistant }

    var body: some View {
        VStack(spacing: 0) {
            header
            AssistantChatView(state: state, chat: chat, commands: commands, translucent: translucent)
        }
        .foregroundStyle(colors.text)
        .background {
            if !translucent {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(colors.pageBackground)
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(colors.isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06), lineWidth: 0.5)
            }
        }
        .overlay(alignment: .leading) { resizeHandle }
        .frame(width: chrome.assistantWidth - 6)
        .padding(.vertical, inset).padding(.trailing, inset)
        .environment(\.colorScheme, colors.isDark ? .dark : .light)
    }

    // MARK: Placement: the page card's margin, and at least a little where the page has none (Top Tabs), with a corner
    // concentric with the window's own.

    private var inset: CGFloat { state.isFullScreen ? 0 : max(4, state.pageMargin) }
    private var radius: CGFloat { state.isFullScreen ? Radius.row : Radius.window - inset }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 4) {
            Text("Assistant").font(.system(size: 16, weight: .medium))
            Spacer()
            headerButton("square.and.pencil", help: "Clear Conversation") { chat.clear() }
                .disabled(chat.messages.isEmpty && chat.draft.isEmpty)
            headerButton("xmark", help: "Close Assistant") { withAnimation(.ikago) { chrome.showPageAssistant = false } }
                .recordLayout("assistant-close")
        }
        .padding(.leading, 18).padding(.trailing, 10).frame(height: 52)
    }

    private func headerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).frame(width: 28, height: 28).contentShape(Circle())
        }
        .buttonStyle(CircleHoverButtonStyle(colors: colors)).foregroundStyle(colors.secondary)
        .help(help).accessibilityLabel(help)
    }

    /// A strip inside the leading edge: drag to resize, or adjust it with VoiceOver.
    private var resizeHandle: some View {
        Color.clear.frame(width: 8).contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    let start = dragStart ?? chrome.assistantWidth
                    dragStart = start
                    resize(to: start - value.translation.width)
                }
                .onEnded { _ in dragStart = nil })
            .help("Drag to resize")
            .accessibilityElement().accessibilityLabel("Assistant width")
            .accessibilityAdjustableAction { direction in
                resize(to: chrome.assistantWidth + (direction == .increment ? 40 : -40))
            }
    }

    private func resize(to width: CGFloat) {
        chrome.assistantWidth = min(max(width, Self.minWidth), max(Self.minWidth, min(Self.maxWidth, maxWidth)))
    }
}
