import AppKit
import PDFKit
import Observation

/// What the Print card shows and prints (`PrintPageSheet`): the page as paginated PDF, made again whenever a choice that
/// changes its layout changes, and finished (page range, headers and footers) whenever one of those does. Both steps run
/// off the main thread, and a newer choice drops the older one's result.
@MainActor
@Observable
final class PrintJob {
    enum Phase: Equatable {
        case rendering
        case ready
        case failed(String)
    }

    private(set) var phase = Phase.rendering
    /// The pages that print, for the preview and the printer.
    private(set) var document: PDFDocument?
    /// The same pages as file data, for Save as PDF.
    private(set) var data: Data?
    /// The pages the engine drew, before the range picks from them.
    private(set) var sourcePages = 0
    /// What is wrong with the choices (a range that isn't pages), and the card says so.
    private(set) var problem: String?

    private let page: WebTab
    private let decoration: PrintPDF.Decoration
    private var source: Data?
    private var rendering: Task<Void, Never>?
    private var finishing: Task<Void, Never>?

    init(page: WebTab, title: String, address: String) {
        self.page = page
        decoration = PrintPDF.Decoration(title: title, address: address, date: Date.now.formatted(date: .abbreviated, time: .omitted))
    }

    var selectedPages: Int { document?.pageCount ?? 0 }

    func cancel() { rendering?.cancel(); finishing?.cancel() }

    /// Has the engine draw the page again with `options.layout`, then finishes it.
    func render(_ options: PrintOptions) {
        rendering?.cancel(); finishing?.cancel()
        phase = .rendering
        rendering = Task { [page] in
            do {
                let pdf = try await page.exportPDF(options.layout)
                try Task.checkCancellation()
                let count = await Task.detached { PrintPDF.pageCount(of: pdf) }.value
                guard count > 0 else { throw PageSaveError.failed }
                source = pdf
                sourcePages = count
                finish(options)
            } catch {
                guard !Task.isCancelled else { return }
                if let reason = (error as? LocalizedError)?.errorDescription { phase = .failed(reason) } else { phase = .failed(error.localizedDescription) }
            }
        }
    }

    /// Picks the pages and draws the headers and footers on the engine's pages.
    func finish(_ options: PrintOptions) {
        guard let source else { return }
        finishing?.cancel()
        let range = PrintPageRange.parse(options.pages)
        let numbers = range.pages(count: sourcePages)
        if range == .invalid {
            problem = "Type pages like 1–3, 5"
            return
        }
        if numbers.isEmpty {
            problem = "The page has \(sourcePages) \(sourcePages == 1 ? "page" : "pages")"
            return
        }
        problem = nil
        let headers = options.headersAndFooters ? decoration : nil
        phase = .rendering
        finishing = Task {
            let finished = await Task.detached { PrintPDF.finish(source, pages: numbers, decoration: headers) }.value
            guard !Task.isCancelled else { return }
            guard let finished, let document = PDFDocument(data: finished) else { return phase = .failed(PageSaveError.failed.errorDescription ?? "") }
            self.document = document
            data = finished
            phase = .ready
        }
    }
}

/// Printing a finished document (`PrintJob.document`) from the Print card: to the printer the card chose with no panel of
/// its own, or through macOS's print panel when the card has no setting for what is wanted.
@MainActor
enum PagePrinter {
    /// The printers this Mac knows, and the one it prints to by default (empty when there is none).
    static var printerNames: [String] { NSPrinter.printerNames }
    static var defaultPrinter: String { NSPrintInfo.shared.printer.name }

    /// The print settings for `options`: the paper and orientation of the pages, the printer and the number of copies.
    /// `saveTo` makes a PDF file of the job instead of sending it anywhere.
    static func printInfo(_ options: PrintOptions, saveTo file: URL? = nil) -> NSPrintInfo {
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.paperSize = options.layout.pageSize
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        if let printer = NSPrinter(name: options.printer) { info.printer = printer }
        info.dictionary()[NSPrintInfo.AttributeKey.copies] = max(1, min(options.copies, 999))
        if let file {
            info.jobDisposition = .save
            info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = file
        }
        return info
    }

    /// Prints `document` from `window`. `panel` shows macOS's print panel as a sheet first; without it the job goes out at
    /// once with a progress sheet. Nothing happens while the window already has a sheet, so none stacks on another.
    @discardableResult
    static func print(_ document: PDFDocument, options: PrintOptions, title: String, panel: Bool, saveTo file: URL? = nil,
                      in window: NSWindow?) -> Bool {
        guard let window, window.attachedSheet == nil,
              let operation = document.printOperation(for: printInfo(options, saveTo: file), scalingMode: .pageScaleDownToFit, autoRotate: true)
        else { NSSound.beep(); return false }
        operation.jobTitle = title
        operation.showsPrintPanel = panel
        operation.showsProgressPanel = file == nil
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        return true
    }

    /// Asks where to put the PDF (its name from the page's title) and writes it there; false when the person cancelled.
    static func savePDF(_ data: Data, title: String, address: String, in window: NSWindow?) async throws -> Bool {
        let panel = NSSavePanel()
        panel.title = "Save as PDF"
        panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.nameFieldStringValue = PageSaver.fileName(title, address) + ".pdf"
        panel.allowedContentTypes = [.pdf]
        let response: NSApplication.ModalResponse
        if let window { response = await panel.beginSheetModal(for: window) } else { response = panel.runModal() }
        guard response == .OK, let url = panel.url else { return false }
        try data.write(to: url, options: .atomic)
        return true
    }
}
