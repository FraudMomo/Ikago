import SwiftUI

/// A tab the assistant reads: its icon and title, a button to load it when it's asleep, and one to take it out.
struct AssistantTabChip: View {
    let tab: TabItem
    let colors: Palette
    let fill: Color
    let load: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            FaviconView(tab: tab, size: 14)
            Text(tab.displayTitle).font(.system(size: 12, weight: .medium)).fadeTruncated()
                .frame(maxWidth: 130, alignment: .leading).fixedSize(horizontal: true, vertical: false)  // hugs a short title, fades a long one at 130 pt
                .opacity(tab.isUnloaded ? 0.6 : 1)
            HStack(spacing: 0) {
                if tab.isUnloaded {
                    button("arrow.down.circle", help: "Load this tab so it can be read", label: "Load \(tab.displayTitle)", action: load)
                }
                button("xmark", help: "Remove this tab from the conversation", label: "Remove \(tab.displayTitle)", action: remove)
            }
        }
        .padding(.leading, 9).padding(.trailing, 3).frame(height: 28)
        .background(Capsule().fill(fill))
        .accessibilityElement(children: .contain)
    }

    private func button(_ symbol: String, help: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .medium)).frame(width: 22, height: 22).contentShape(Circle())
        }
        .buttonStyle(CircleHoverButtonStyle(colors: colors)).foregroundStyle(colors.secondary)
        .help(help).accessibilityLabel(label)
    }
}

/// The "+" that adds tabs: the Space's open web pages that aren't in the conversation yet.
struct AssistantTabPicker: View {
    let state: BrowserState
    let chat: AssistantChat
    let colors: Palette
    @State private var open = false
    @State private var hovering = false

    private var choices: [TabItem] {
        let chosen = Set(chat.contextTabs(in: state).map(\.id))
        return state.spaceTabs.filter { AddressResolver.isWebURL($0.url) && !chosen.contains($0.id) }
    }

    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName: "plus").font(.system(size: 12, weight: .medium))
                .frame(width: 28, height: 28)
                .foregroundStyle(colors.secondary)
                .background(Circle().strokeBorder(colors.separator.opacity(1.6), lineWidth: 0.5))
                .background(Circle().fill(colors.hover.opacity(hovering ? 1.4 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .disabled(!chat.canAddTab(in: state))
        .help(chat.canAddTab(in: state) ? "Add tabs to the conversation" : "Up to \(AssistantBudget.maxTabs) tabs at a time")
        .accessibilityLabel("Add tabs")
        .popover(isPresented: $open, arrowEdge: .top) { list }
    }

    private var list: some View {
        let choices = choices
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                if choices.isEmpty {
                    Text("No other web pages are open.").font(.system(size: 12.5)).foregroundStyle(.secondary).padding(10)
                }
                ForEach(choices, id: \.id) { tab in
                    AssistantTabChoice(tab: tab, colors: colors) {
                        chat.add(tab.id, in: state)
                        if !chat.canAddTab(in: state) { open = false }
                    }
                }
            }
            .padding(6)
        }
        .frame(width: 280).frame(maxHeight: 280).fixedSize(horizontal: false, vertical: true)
    }
}

private struct AssistantTabChoice: View {
    let tab: TabItem
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                FaviconView(tab: tab, size: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tab.displayTitle).font(.system(size: 12.5, weight: .medium)).fadeTruncated()
                    Text(tab.isUnloaded ? "\(tab.addressLabel) · not loaded" : tab.addressLabel)
                        .font(.system(size: 11.5)).foregroundStyle(.secondary).fadeTruncated()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 8).frame(height: 40).contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Color.primary.opacity(hovering ? 0.08 : 0)))
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .accessibilityLabel("Add \(tab.displayTitle)")
    }
}

/// A tab an answer was written from; it opens that tab (or its address again if the tab has closed).
struct AssistantSourceLink: View {
    let source: AssistantSource
    let number: Int?
    let colors: Palette
    let fill: Color
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                if let number { Text("\(number)").font(.system(size: 11, weight: .semibold)).foregroundStyle(colors.secondary) }
                FaviconView(pageURL: source.url, size: 13)
                Text(source.title).font(.system(size: 11.5, weight: .medium)).fadeTruncated()
                    .frame(maxWidth: 130, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 9).frame(height: 24)
            .background(Capsule().fill(fill))
            .overlay(Capsule().fill(colors.hover.opacity(hovering ? 1.4 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .help("Go to \(source.title)")
        .accessibilityLabel("Source \(number.map(String.init) ?? ""): \(source.title)")
    }
}
