import SwiftUI

/// Save Page body inside the unified Print & Save modal (`PrintPageSheet`): PDF (printable pages or one continuous
/// single-page PDF), Document (web archive, HTML, or text), and Image (full page or visible area, as PNG or JPEG).
struct SavePageContent: View {
    let state: BrowserState
    weak var commands: BrowserCommands?
    let colors: Palette
    let close: () -> Void

    /// The last choice, for the next time this session.
    @MainActor private static var lastFormat: PageSaveFormat = .longPDF
    @State private var format = SavePageContent.lastFormat
    @State private var busy: Busy?
    @State private var problem: String?
    @State private var copied = false

    private enum Busy { case saving, copying }

    private var engine: BrowserEngine { state.activeTab?.engine ?? BrowserRuntime.engine }
    private var isVisible: Bool { format == .visiblePNG || format == .visibleJPEG }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("PDF") {
                option(.longPDF, title: "Single-Page PDF", symbol: "scroll.fill", tint: .pink, detail: "Whole page on one continuous page")
                option(.pdf, title: "Paginated PDF", symbol: "doc.richtext.fill", tint: .red, detail: "Pages to print or share")
            }
            section("Document") {
                option(.archive, symbol: "archivebox.fill", tint: .green, detail: "Everything, opens offline")
                option(.html, symbol: "chevron.left.forwardslash.chevron.right", tint: .orange, detail: "The page’s markup")
                option(.text, symbol: "text.alignleft", tint: .gray, detail: "Just the words")
            }
            section("Image") {
                option(format.isImage && !isVisible ? format : .fullPNG, symbol: "photo.fill", tint: .blue,
                       detail: "The whole page in one image")
                option(isVisible ? format : .visiblePNG, symbol: "rectangle.dashed", tint: .teal, detail: "What’s on screen")
            }
            if format.isImage {
                HStack(spacing: 10) {
                    Text("Image format").font(.system(size: 12)).foregroundStyle(colors.secondary)
                    HStack(spacing: 2) {
                        imageTypePill("PNG", selected: !format.isJPEG) { format = format.withJPEG(false) }
                        imageTypePill("JPEG", selected: format.isJPEG) { format = format.withJPEG(true) }
                    }
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(colors.text.opacity(0.06)))
                    Text(format.isJPEG ? "Smaller file" : "Sharpest")
                        .font(.system(size: 11.5))
                        .foregroundStyle(colors.tertiary)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            footer
        }
        .animation(.ikagoQuick, value: format)
        .animation(.ikagoQuick, value: problem)
        .animation(.ikagoQuick, value: copied)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SiteCardHeading(title: title, colors: colors)
            HStack(spacing: 8) { content() }
        }
    }

    private func option(_ choice: PageSaveFormat, title: String? = nil, symbol: String, tint: Color, detail: String) -> some View {
        SaveOptionTile(
            title: title ?? choice.title(for: engine),
            detail: detail,
            symbol: symbol,
            tint: tint,
            selected: choice == format,
            colors: colors
        ) {
            format = choice
            problem = nil
            copied = false
        }
    }

    private func imageTypePill(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? colors.text : colors.secondary)
                .padding(.horizontal, 12)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: Radius.inner - 2, style: .continuous)
                        .fill(selected ? ModalMetrics.card(colors) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(colors.attention)
                    .lineLimit(2)
                    .transition(.opacity)
            } else if copied {
                Label("Copied to clipboard", systemImage: "checkmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(colors.secondary)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
            // Images, HTML and text can go straight to the clipboard; archives and PDFs only make sense as files.
            if format.isImage || format == .text || format == .html {
                Button { run(copy: true) } label: {
                    if busy == .copying { ProgressView().controlSize(.small) } else { Text("Copy") }
                }
                .buttonStyle(InkButtonStyle(colors: colors))
                .disabled(busy != nil)
                .help("Copy to clipboard")
            }
            Button { run(copy: false) } label: {
                if busy == .saving { ProgressView().controlSize(.small) } else { Text("Save…") }
            }
            .buttonStyle(InkButtonStyle(colors: colors, prominent: true))
            .keyboardShortcut(.defaultAction)
            .disabled(busy != nil)
            .help("Choose where to save this file")
        }
        .padding(.top, 2)
    }

    private func run(copy: Bool) {
        guard let commands else { return }
        Self.lastFormat = format
        problem = nil
        copied = false
        busy = copy ? .copying : .saving
        Task { @MainActor in
            defer { busy = nil }
            do {
                let done = try await commands.savePage(format, copy: copy)
                if copy { copied = true } else if done { close() }
            } catch {
                problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

private struct SaveOptionTile: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    let selected: Bool
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                SettingTile(symbol: symbol, tint: tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(colors.text)
                        .lineLimit(1)
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(colors.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
            .padding(11)
            .background(shape.fill(selected ? ModalMetrics.inset(colors) : ModalMetrics.inset(colors).opacity(hovering ? 0.95 : 0.72)))
            .overlay(shape.strokeBorder(selected ? colors.ink : ModalMetrics.insetBorder(colors), lineWidth: selected ? 1.5 : 0.5))
            .contentShape(shape)
        }
        .buttonStyle(SiteCardPressStyle(scale: 0.98))
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .animation(.ikagoQuick, value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
