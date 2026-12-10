import PDFKit
import SwiftUI

/// Unified Print & Save modal (⌘P, ⌘S, File ▸ Print / Save Page…, Site Card ▸ Save Page, command bar).
/// Switches smoothly between Print (live paginated preview + layout/printer controls + direct Pages PDF / Single-Page PDF
/// export) and Save Page (PDF, Web Archive, HTML, Text, and Full/Visible Image).
struct PrintPageSheet: View {
    enum Mode: Hashable { case print, save }

    let state: BrowserState
    weak var commands: BrowserCommands?
    @Binding var mode: Mode
    let close: () -> Void

    /// The last print choices, for the next time this session.
    @MainActor static var lastOptions = PrintOptions()
    @State private var options = PrintPageSheet.lastOptions
    @State private var customPages = !PrintPageSheet.lastOptions.pages.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    @State private var job: PrintJob?
    @State private var printers = PagePrinter.printerNames
    @State private var savingKind: SavingKind?
    @State private var problem: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum SavingKind { case pagesPDF, singlePagePDF }

    private var engine: BrowserEngine { state.activeTab?.engine ?? BrowserRuntime.engine }
    private var canSaveAsPage: Bool { state.activeTab.map { AddressResolver.isWebURL($0.url) } ?? false }
    private var printer: String {
        printers.contains(options.printer)
            ? options.printer
            : (printers.contains(PagePrinter.defaultPrinter) ? PagePrinter.defaultPrinter : printers.first ?? "")
    }
    private var canPrint: Bool { job?.phase == .ready && job?.problem == nil && !printers.isEmpty && savingKind == nil }
    private var canSavePDF: Bool { job?.phase == .ready && job?.problem == nil && savingKind == nil }

    var body: some View {
        let colors = state.palette.card
        GeometryReader { proxy in
            let wide = proxy.size.width >= 820
            let modalWidth: CGFloat = mode == .print ? (wide ? 796 : 440) : 540
            VStack(alignment: .leading, spacing: 18) {
                header(colors)
                if mode == .print {
                    printBody(colors, wide: wide)
                        .transition(.opacity)
                } else {
                    SavePageContent(state: state, commands: commands, colors: colors, close: close)
                        .transition(.opacity)
                }
            }
            .padding(22)
            .frame(width: modalWidth)
            .modalSurface(colors)
            .foregroundStyle(colors.text)
            .environment(\.colorScheme, colors.isDark ? .dark : .light)
            .animation(reduceMotion ? nil : .ikagoQuick, value: mode)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onExitCommand(perform: close)
        .animation(reduceMotion ? nil : .ikagoQuick, value: problem)
        .animation(reduceMotion ? nil : .ikagoQuick, value: job?.problem)
        .animation(reduceMotion ? nil : .ikagoQuick, value: customPages)
        .task(id: mode) {
            guard mode == .print, job == nil else { return }
            guard let made = commands?.printJob() else { return problem = PageSaveError.failed.errorDescription }
            job = made
            made.render(options)
        }
        .onDisappear { job?.cancel() }
        .onChange(of: options.layout) { _, _ in job?.render(options) }
        .onChange(of: options.pages) { _, _ in job?.finish(options) }
        .onChange(of: options.headersAndFooters) { _, _ in job?.finish(options) }
        .onChange(of: options) { _, options in Self.lastOptions = options }
    }

    // MARK: Header

    private func header(_ colors: Palette) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Group {
                if let tab = state.activeTab {
                    FaviconView(tab: tab, size: 18)
                } else {
                    CardSymbol(name: mode == .print ? "printer" : "arrow.down.doc", colors: colors)
                }
            }
            .frame(width: 34, height: 34)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ModalMetrics.field(colors)))

            VStack(alignment: .leading, spacing: 1) {
                Text(mode == .print ? "Print" : "Save Page")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(colors.text)
                if let title = state.activeTab?.displayTitle, !title.isEmpty {
                    Text(title)
                        .font(.system(size: 11.5))
                        .foregroundStyle(colors.secondary)
                        .lineLimit(1)
                        .fadeTruncated()
                }
            }

            Spacer(minLength: 8)

            if canSaveAsPage {
                modeSwitcher(colors)
            }

            ModalCloseButton(colors: colors, action: close)
        }
    }

    private func modeSwitcher(_ colors: Palette) -> some View {
        HStack(spacing: 2) {
            modePill(.print, title: "Print", symbol: "printer", colors: colors)
            modePill(.save, title: "Save Page", symbol: "arrow.down.doc", colors: colors)
        }
        .padding(3)
        .background(Capsule().fill(ModalMetrics.field(colors)))
    }

    private func modePill(_ target: Mode, title: String, symbol: String, colors: Palette) -> some View {
        let selected = mode == target
        return ModePillButton(title: title, symbol: symbol, selected: selected, colors: colors) {
            mode = target
        }
    }

    // MARK: Print Body

    @ViewBuilder
    private func printBody(_ colors: Palette, wide: Bool) -> some View {
        if wide {
            HStack(alignment: .top, spacing: 18) {
                previewStage(colors)
                    .frame(maxWidth: .infinity)
                    .frame(height: 444)
                inspector(colors)
                    .frame(width: 320)
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                previewStage(colors)
                    .frame(height: 220)
                inspector(colors)
            }
        }
        printFooter(colors)
    }

    // MARK: Preview Stage

    private func previewStage(_ colors: Palette) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        let stageFill = colors.isDark ? Color.black.opacity(0.28) : Color.black.opacity(0.05)
        return ZStack(alignment: .bottom) {
            ZStack {
                PrintPreview(document: job?.document)
                    .padding(10)
                    .opacity(job?.phase == .rendering ? 0.35 : 1)
                    .animation(reduceMotion ? nil : .ikagoQuick, value: job?.phase)
                if job?.phase == .rendering || job == nil {
                    VStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Rendering preview…")
                            .font(.system(size: 11.5))
                            .foregroundStyle(colors.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(ModalMetrics.card(colors).opacity(0.92)))
                }
                if case .failed(let reason) = job?.phase {
                    Label(reason, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 12))
                        .foregroundStyle(colors.attention)
                        .multilineTextAlignment(.center)
                        .padding(16)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let label = pageCountLabel {
                Text(label)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(colors.text.opacity(0.88))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(ModalMetrics.card(colors).opacity(colors.isDark ? 0.88 : 0.94))
                            .shadow(color: .black.opacity(colors.isDark ? 0.35 : 0.12), radius: 6, y: 2)
                    )
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(colors.isDark ? 0.12 : 0.06), lineWidth: 0.5))
                    .padding(.bottom, 12)
                    .transition(.opacity)
            }
        }
        .background(shape.fill(stageFill))
        .overlay(shape.strokeBorder(Color.primary.opacity(colors.isDark ? 0.08 : 0.06), lineWidth: 0.5))
        .clipShape(shape)
    }

    private var pageCountLabel: String? {
        guard let job, job.document != nil else { return nil }
        let selected = job.selectedPages
        let noun = { (count: Int) in count == 1 ? "page" : "pages" }
        return selected == job.sourcePages
            ? "\(selected) \(noun(selected))"
            : "\(selected) of \(job.sourcePages) \(noun(job.sourcePages))"
    }

    // MARK: Inspector

    private func inspector(_ colors: Palette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            inspectorGroup("Destination", colors: colors) {
                inspectorRow("Printer", colors: colors) {
                    if printers.isEmpty {
                        Text("No printer set up")
                            .font(.system(size: 12))
                            .foregroundStyle(colors.tertiary)
                            .lineLimit(1)
                            .help("Add a printer in System Settings, or save the page as a PDF")
                    } else {
                        CompactMenu(
                            value: printer,
                            choices: printers.map { name in
                                MenuChoice(title: name, isOn: name == printer, symbol: "printer") {
                                    options.printer = name
                                }
                            }
                        )
                        .help("The printer to print on")
                    }
                }
                inspectorDivider
                inspectorRow("Copies", colors: colors) {
                    CopiesStepper(copies: $options.copies, colors: colors)
                }
                inspectorDivider
                inspectorRow("Pages", colors: colors) {
                    HStack(spacing: 2) {
                        SmallSegmentButton(title: "All", selected: !customPages, colors: colors) {
                            customPages = false
                            if !options.pages.isEmpty { options.pages = "" }
                        }
                        SmallSegmentButton(title: "Custom", selected: customPages, colors: colors) {
                            customPages = true
                        }
                    }
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(colors.text.opacity(0.06)))
                }
                if customPages {
                    TextField("e.g. 1–3, 5", text: $options.pages)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
                                .fill(colors.isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
                                .strokeBorder(job?.problem != nil ? colors.attention.opacity(0.75) : Color.primary.opacity(0.08), lineWidth: 0.75)
                        )
                        .help("Type pages and ranges like 1–3, 5")
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }

            inspectorGroup("Page Setup", colors: colors) {
                HStack(spacing: 8) {
                    OrientationCard(title: "Portrait", landscape: false, selected: !options.layout.landscape, colors: colors) {
                        options.layout.landscape = false
                    }
                    OrientationCard(title: "Landscape", landscape: true, selected: options.layout.landscape, colors: colors) {
                        options.layout.landscape = true
                    }
                }
                .padding(.vertical, 2)
                inspectorDivider
                inspectorRow("Paper size", colors: colors) {
                    CompactMenu(
                        value: options.layout.paper.title,
                        choices: PrintPaper.allCases.map { paper in
                            MenuChoice(title: paper.title, isOn: paper == options.layout.paper) {
                                options.layout.paper = paper
                            }
                        }
                    )
                    .help("The size of the paper")
                }
                if engine.scalesPrints {
                    inspectorDivider
                    inspectorRow("Scale", colors: colors) {
                        CompactMenu(
                            value: "\(options.layout.scalePercent)%",
                            choices: PrintLayout.scales.map { percent in
                                MenuChoice(title: "\(percent)%", isOn: percent == options.layout.scalePercent) {
                                    options.layout.scalePercent = percent
                                }
                            }
                        )
                        .help("100% lays the page out at the paper’s width; less fits more on a page")
                    }
                }
                if engine.printsBackgroundChoice {
                    inspectorDivider
                    inspectorRow("Backgrounds", colors: colors) {
                        Toggle("Backgrounds", isOn: $options.layout.backgrounds)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .help("Print background colors and images")
                    }
                }
                inspectorDivider
                inspectorRow("Headers & footers", colors: colors) {
                    Toggle("Headers and footers", isOn: $options.headersAndFooters)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .help("Print the page’s title, address, date and page numbers in the margins")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SiteCardHeading(title: "Save as PDF", colors: colors)
                HStack(spacing: 8) {
                    QuickPDFButton(
                        title: "Pages PDF",
                        subtitle: "Multi-page",
                        symbol: "doc.richtext.fill",
                        tint: .red,
                        busy: savingKind == .pagesPDF,
                        colors: colors
                    ) {
                        Task { await savePaginatedPDF() }
                    }
                    .disabled(!canSavePDF)
                    .help("Save these paginated pages as a PDF file")

                    if canSaveAsPage {
                        QuickPDFButton(
                            title: "One-Page PDF",
                            subtitle: "No page breaks",
                            symbol: "scroll.fill",
                            tint: .pink,
                            busy: savingKind == .singlePagePDF,
                            colors: colors
                        ) {
                            Task { await saveSinglePagePDF() }
                        }
                        .disabled(savingKind != nil)
                        .help("Save the entire page as one continuous single-page PDF")
                    }
                }
            }
        }
    }

    private func inspectorGroup<Content: View>(_ title: String, colors: Palette, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SiteCardHeading(title: title, colors: colors)
            VStack(alignment: .leading, spacing: 8) { content() }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modalInset(colors, radius: Radius.card)
        }
    }

    private func inspectorRow<Control: View>(_ label: String, colors: Palette, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(colors.secondary)
                .lineLimit(1)
                .fadeTruncated()
            Spacer(minLength: 6)
            control()
        }
        .frame(minHeight: 24)
    }

    private var inspectorDivider: some View {
        Rectangle().fill(Color.primary.opacity(0.06)).frame(height: 0.5)
    }

    // MARK: Footer

    private func printFooter(_ colors: Palette) -> some View {
        HStack(spacing: 10) {
            Button("System Dialog…") { run(panel: true) }
                .buttonStyle(CardLinkButtonStyle(colors: colors))
                .disabled(!canSavePDF)
                .help("Print with macOS’s print panel, for printer settings this card doesn’t have")

            if let message = job?.problem ?? problem {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(colors.attention)
                    .lineLimit(1)
                    .fadeTruncated()
                    .transition(.opacity)
            }

            Spacer(minLength: 0)

            Button("Cancel", action: close)
                .buttonStyle(InkButtonStyle(colors: colors))
                .keyboardShortcut(.cancelAction)
                .help("Close without printing")

            Button("Print") { run(panel: false) }
                .buttonStyle(InkButtonStyle(colors: colors, prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(!canPrint)
                .help(printers.isEmpty ? "No printer is set up" : "Print these pages")
        }
    }

    // MARK: Actions

    private func run(panel: Bool) {
        guard let document = job?.document else { return }
        Self.lastOptions = options
        var chosen = options
        chosen.printer = printer
        if commands?.printDocument(document, options: chosen, panel: panel) == true { close() } else { problem = "Another sheet is open" }
    }

    private func savePaginatedPDF() async {
        guard let data = job?.data else { return }
        problem = nil
        savingKind = .pagesPDF
        defer { savingKind = nil }
        do {
            if try await commands?.savePrintedPDF(data) == true { close() }
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func saveSinglePagePDF() async {
        guard let commands else { return }
        problem = nil
        savingKind = .singlePagePDF
        defer { savingKind = nil }
        do {
            if try await commands.savePage(.longPDF, copy: false) { close() }
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - Controls

private struct ModePillButton: View {
    let title: String
    let symbol: String
    let selected: Bool
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(selected ? colors.inkInverse : (hovering ? colors.text : colors.secondary))
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(
                Capsule().fill(
                    selected ? colors.ink : (hovering ? colors.text.opacity(0.07) : .clear)
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(SiteCardPressStyle(scale: 0.96))
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .animation(.ikagoQuick, value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SmallSegmentButton: View {
    let title: String
    let selected: Bool
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? colors.text : (hovering ? colors.text : colors.secondary))
                .padding(.horizontal, 10)
                .frame(height: 20)
                .background(
                    RoundedRectangle(cornerRadius: Radius.inner - 2, style: .continuous)
                        .fill(selected ? ModalMetrics.card(colors) : (hovering ? colors.text.opacity(0.05) : .clear))
                        .shadow(color: .black.opacity(selected ? (colors.isDark ? 0.3 : 0.08) : 0), radius: 2, y: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .animation(.ikagoQuick, value: selected)
    }
}

private struct CopiesStepper: View {
    @Binding var copies: Int
    let colors: Palette

    var body: some View {
        HStack(spacing: 2) {
            StepButton(symbol: "minus", disabled: copies <= 1, colors: colors) {
                copies = max(1, copies - 1)
            }
            .help("Fewer copies")
            Text("\(copies)")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(colors.text)
                .frame(minWidth: 26)
                .multilineTextAlignment(.center)
            StepButton(symbol: "plus", disabled: copies >= 99, colors: colors) {
                copies = min(99, copies + 1)
            }
            .help("More copies")
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(colors.text.opacity(0.06)))
    }

    private struct StepButton: View {
        let symbol: String
        let disabled: Bool
        let colors: Palette
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(colors.text.opacity(disabled ? 0.25 : 0.85))
                    .frame(width: 22, height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.inner - 2, style: .continuous)
                            .fill(hovering && !disabled ? colors.text.opacity(0.1) : .clear)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(disabled)
            .onHover { hovering = $0 }
            .animation(.ikagoQuick, value: hovering)
        }
    }
}

private struct OrientationCard: View {
    let title: String
    let landscape: Bool
    let selected: Bool
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        Button(action: action) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .strokeBorder(selected ? colors.ink : colors.secondary, lineWidth: 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(selected ? colors.ink.opacity(0.12) : .clear)
                    )
                    .frame(width: landscape ? 18 : 13, height: landscape ? 13 : 18)
                Text(title)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? colors.text : colors.secondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background(shape.fill(selected ? ModalMetrics.card(colors) : colors.text.opacity(hovering ? 0.06 : 0.02)))
            .overlay(shape.strokeBorder(selected ? colors.ink.opacity(0.55) : Color.primary.opacity(hovering ? 0.1 : 0.05), lineWidth: selected ? 1.25 : 0.5))
            .contentShape(shape)
        }
        .buttonStyle(SiteCardPressStyle(scale: 0.97))
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
        .animation(.ikagoQuick, value: selected)
        .help(landscape ? "Pages on their side" : "Pages upright")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct QuickPDFButton: View {
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    let busy: Bool
    let colors: Palette
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        Button(action: action) {
            HStack(spacing: 9) {
                Group {
                    if busy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                }
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(tint.opacity(colors.isDark ? 0.2 : 0.12)))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(colors.text)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(colors.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(ModalMetrics.inset(colors).opacity(hovering && enabled ? 1 : 0.85)))
            .overlay(shape.strokeBorder(ModalMetrics.insetBorder(colors), lineWidth: 0.5))
            .contentShape(shape)
        }
        .buttonStyle(SiteCardPressStyle(scale: 0.97))
        .opacity(enabled ? 1 : 0.45)
        .onHover { hovering = $0 }
        .animation(.ikagoQuick, value: hovering)
    }
}

/// The pages in a column, scrolled and zoomed to the card's width. A new document opens at the page the old one was on.
private struct PrintPreview: NSViewRepresentable {
    let document: PDFDocument?

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePageContinuous
        view.autoScales = true
        view.displaysPageBreaks = true
        view.pageBreakMargins = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        view.backgroundColor = .clear
        view.setAccessibilityLabel("Print preview")
        if let scroll = view.subviews.compactMap({ $0 as? NSScrollView }).first {
            scroll.drawsBackground = false
            scroll.scrollerStyle = .overlay
        }
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        guard view.document !== document else { return }
        let index = view.currentPage.flatMap { view.document?.index(for: $0) } ?? 0
        view.document = document
        if let document, let page = document.page(at: min(index, document.pageCount - 1)) { view.go(to: page) }
    }
}
