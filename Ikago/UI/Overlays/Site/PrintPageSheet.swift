import PDFKit
import SwiftUI

/// Print (⌘P, File ▸ Print, the page menu, the command bar): the pages as they will come out on the left, scrolling,
/// and the choices on the right. Layout choices (orientation, paper, scale, backgrounds) have the engine draw the page
/// again; page range, headers and footers only finish what it drew (`PrintJob`). Print goes straight to the chosen
/// printer; Show System Dialog hands the same pages and settings to macOS's print panel for what the card doesn't offer.
struct PrintPageSheet: View {
    let state: BrowserState
    weak var commands: BrowserCommands?
    let close: () -> Void
    /// The last choices, for the next time this session.
    @MainActor static var lastOptions = PrintOptions()
    @State private var options = PrintPageSheet.lastOptions
    @State private var job: PrintJob?
    @State private var printers = PagePrinter.printerNames
    @State private var saving = false
    @State private var problem: String?

    private var engine: BrowserEngine { state.activeTab?.engine ?? BrowserRuntime.engine }
    private var printer: String { printers.contains(options.printer) ? options.printer : (printers.contains(PagePrinter.defaultPrinter) ? PagePrinter.defaultPrinter : printers.first ?? "") }
    private var canPrint: Bool { job?.phase == .ready && job?.problem == nil && !printers.isEmpty && !saving }
    private var canSave: Bool { job?.phase == .ready && job?.problem == nil && !saving }

    var body: some View {
        let colors = state.palette.card
        GeometryReader { proxy in
            let wide = proxy.size.width >= 780
            VStack(alignment: .leading, spacing: 16) {
                header(colors)
                if wide {
                    HStack(alignment: .top, spacing: 16) {
                        preview(colors).frame(width: 300, height: 352)
                        choices(colors).frame(width: 340)
                    }
                } else {
                    preview(colors).frame(height: 200)
                    choices(colors)
                }
                footer(colors, wide: wide)
            }
            .padding(20)
            .frame(width: wide ? 720 : 380)
            .modalSurface(colors)
            .foregroundStyle(colors.text)
            .environment(\.colorScheme, colors.isDark ? .dark : .light)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onExitCommand(perform: close)
        .animation(.ikagoQuick, value: problem)
        .animation(.ikagoQuick, value: job?.problem)
        .task {
            guard job == nil, let made = commands?.printJob() else { return problem = PageSaveError.failed.errorDescription }
            job = made
            made.render(options)
        }
        .onDisappear { job?.cancel() }
        .onChange(of: options.layout) { _, _ in job?.render(options) }
        .onChange(of: options.pages) { _, _ in job?.finish(options) }
        .onChange(of: options.headersAndFooters) { _, _ in job?.finish(options) }
        .onChange(of: options) { _, options in Self.lastOptions = options }
    }

    private func header(_ colors: Palette) -> some View {
        CardHeader(title: "Print", subtitle: state.activeTab?.displayTitle, colors: colors, close: close) {
            if let tab = state.activeTab { FaviconView(tab: tab, size: 16) } else { CardSymbol(name: "printer", colors: colors) }
        }
    }

    // MARK: Preview

    private func preview(_ colors: Palette) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return VStack(spacing: 6) {
            ZStack {
                PrintPreview(document: job?.document)
                    .opacity(job?.phase == .rendering ? 0.45 : 1)
                    .animation(.ikagoQuick, value: job?.phase)
                if job?.phase == .rendering || job == nil { ProgressView().controlSize(.small) }
                if case .failed(let reason) = job?.phase {
                    Label(reason, systemImage: "exclamationmark.triangle").font(.system(size: 11.5)).foregroundStyle(colors.attention)
                        .multilineTextAlignment(.center).padding(16)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(shape.fill(ModalMetrics.field(colors)))
            .clipShape(shape)
            Text(pageCount).font(.system(size: 11.5)).foregroundStyle(colors.secondary).lineLimit(1)
        }
    }

    private var pageCount: String {
        guard let job, job.document != nil else { return " " }
        let selected = job.selectedPages
        let noun = { (count: Int) in count == 1 ? "page" : "pages" }
        return selected == job.sourcePages ? "\(selected) \(noun(selected))" : "\(selected) of \(job.sourcePages) \(noun(job.sourcePages))"
    }

    // MARK: Choices

    private func choices(_ colors: Palette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            section("Printer", colors: colors) {
                row("Printer", colors: colors) {
                    if printers.isEmpty {
                        Text("No printer set up").font(.system(size: 12)).foregroundStyle(colors.tertiary).lineLimit(1)
                            .help("Add a printer in System Settings, or save the page as a PDF")
                    } else {
                        Picker("Printer", selection: Binding(get: { printer }, set: { options.printer = $0 })) {
                            ForEach(printers, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden().pickerStyle(.menu).help("The printer to print on")
                    }
                }
                row("Copies", colors: colors) {
                    Text("\(options.copies)").font(.system(size: 12).monospacedDigit()).frame(minWidth: 22, alignment: .trailing)
                    Stepper("Copies", value: $options.copies, in: 1...99).labelsHidden().help("How many copies to print")
                }
                row("Pages", colors: colors) {
                    TextField("All, or e.g. 1–3, 5", text: $options.pages)
                        .textFieldStyle(.plain).font(.system(size: 12))
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ModalMetrics.field(colors)))
                        .help("Leave empty for every page, or type pages and ranges like 1–3, 5")
                }
            }
            section("Layout", colors: colors) {
                row("Orientation", colors: colors) {
                    Picker("Orientation", selection: $options.layout.landscape) {
                        Text("Portrait").tag(false)
                        Text("Landscape").tag(true)
                    }
                    .labelsHidden().pickerStyle(.segmented).help("Pages upright or on their side")
                }
                row("Paper size", colors: colors) {
                    Picker("Paper size", selection: $options.layout.paper) {
                        ForEach(PrintPaper.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.menu).help("The size of the paper")
                }
                if engine.scalesPrints {
                    row("Scale", colors: colors) {
                        Picker("Scale", selection: $options.layout.scalePercent) {
                            ForEach(PrintLayout.scales, id: \.self) { Text("\($0)%").tag($0) }
                        }
                        .labelsHidden().pickerStyle(.menu).help("100% lays the page out at the paper’s width; less fits more on a page")
                    }
                }
                if engine.printsBackgroundChoice {
                    row("Backgrounds", colors: colors) {
                        Toggle("Backgrounds", isOn: $options.layout.backgrounds).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            .help("Print background colors and images")
                    }
                }
                row("Headers and footers", colors: colors) {
                    Toggle("Headers and footers", isOn: $options.headersAndFooters).labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .help("Print the page’s title, address, the date and page numbers in the margins")
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, colors: Palette, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SiteCardHeading(title: title, colors: colors)
            VStack(alignment: .leading, spacing: 8) { content() }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modalInset(colors, radius: Radius.card)
        }
    }

    private func row<Control: View>(_ label: String, colors: Palette, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 12)).foregroundStyle(colors.secondary).lineLimit(1).fadeTruncated()
                .frame(width: 128, alignment: .leading)
            HStack(spacing: 6) { control() }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 24)
    }

    // MARK: Footer

    private func footer(_ colors: Palette, wide: Bool) -> some View {
        HStack(spacing: 8) {
            Button("Show System Dialog…") { run(panel: true) }
                .buttonStyle(CardLinkButtonStyle(colors: colors))
                .disabled(!canSave)
                .help("Print with macOS’s print panel, for printer settings this card doesn’t have")
            if let message = job?.problem ?? problem {
                Label(message, systemImage: "exclamationmark.triangle").font(.system(size: 11.5)).foregroundStyle(colors.attention)
                    .lineLimit(1).fadeTruncated().transition(.opacity)
            }
            Spacer(minLength: 0)
            Button { Task { await saveAsPDF() } } label: {
                if saving { ProgressView().controlSize(.small) } else { Text("Save as PDF…") }
            }
            .buttonStyle(InkButtonStyle(colors: colors)).disabled(!canSave).help("Save these pages as a PDF file")
            Button("Cancel", action: close)
                .buttonStyle(InkButtonStyle(colors: colors)).keyboardShortcut(.cancelAction).help("Close without printing")
            Button("Print") { run(panel: false) }
                .buttonStyle(InkButtonStyle(colors: colors, prominent: true)).keyboardShortcut(.defaultAction).disabled(!canPrint)
                .help(printers.isEmpty ? "No printer is set up" : "Print these pages")
        }
    }

    private func run(panel: Bool) {
        guard let document = job?.document else { return }
        Self.lastOptions = options
        var chosen = options
        chosen.printer = printer
        if commands?.printDocument(document, options: chosen, panel: panel) == true { close() } else { problem = "Another sheet is open" }
    }

    private func saveAsPDF() async {
        guard let data = job?.data else { return }
        saving = true
        defer { saving = false }
        do {
            if try await commands?.savePrintedPDF(data) == true { close() }
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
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
        view.pageBreakMargins = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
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
