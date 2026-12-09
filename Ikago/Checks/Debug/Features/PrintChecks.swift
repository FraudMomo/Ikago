#if DEBUG
import AppKit
import PDFKit

/// Print (⌘P) on the engine in front: Ikago's own card opens (one per window, never with a sheet or a panel of its own),
/// its pages draw with the layout chosen (landscape, paper, scale, backgrounds) and are finished with the page range and
/// headers and footers, and printing from the card puts out one job and never stacks a second sheet.
@MainActor
enum PrintChecks {
    static func run(_ browser: BrowserWindowController, base: String) async {
        var failures = 0
        func check(_ value: Bool, _ label: String) {
            print("IKTEST print \(value ? "PASS" : "FAIL") \(label)")
            if !value { failures += 1 }
        }
        defer { print("IKTEST printchecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)") }
        func wait(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
            for _ in 0..<Int(seconds * 10) { if condition() { return true }; try? await Task.sleep(for: .milliseconds(100)) }
            return condition()
        }

        // The page range as typed.
        check(PrintPageRange.parse("1-3, 5").pages(count: 10) == [1, 2, 3, 5], "“1-3, 5” is pages 1, 2, 3 and 5")
        check(PrintPageRange.parse("1–3; 5").pages(count: 10) == [1, 2, 3, 5], "an en dash and a semicolon work too")
        check(PrintPageRange.parse("  ") == .all && PrintPageRange.parse("").pages(count: 3) == [1, 2, 3], "empty means every page")
        check(PrintPageRange.parse("0") == .invalid && PrintPageRange.parse("1, 0") == .invalid, "page 0 isn't a page")
        check(PrintPageRange.parse("3-1") == .invalid, "a range runs low to high")
        check(PrintPageRange.parse("99999999999999999999").pages(count: 5).isEmpty, "a number past every integer is a page that isn't there")
        check(PrintPageRange.parse("2-99999999999999999999").pages(count: 5) == [2, 3, 4, 5], "a range past the end stops at the end")
        check(["abc", "1-", "-3", "1-2-3", ",", "1e3", "٣", "1 2"].allSatisfy { PrintPageRange.parse($0) == .invalid }, "anything else is invalid")
        check(PrintPageRange.parse("5, 2, 2, 1-3").pages(count: 9) == [1, 2, 3, 5], "pages come once, in order")
        check(PrintPageRange.parse("1-3").pages(count: 0).isEmpty, "no pages, no selection")

        let state = browser.state
        guard let tab = state.newTab(url: base + "/print.html"), let window = browser.window else { return check(false, "the fixture opens") }
        defer { state.closeTab(tab.id) }
        _ = await wait(10) { !(browser.activeController?.page?.isLoading ?? true) }
        try? await Task.sleep(for: .milliseconds(500))
        let engine = browser.activeController?.page?.engine ?? .webkit
        print("IKTEST print engine \(engine.rawValue)")

        // The card: one per window, never a sheet or panel of its own, and Save Page doesn't sit under it.
        let panels = { NSApp.windows.filter { $0.isVisible && $0 is NSPanel && $0.sheetParent == nil }.count }
        let before = panels()
        browser.printCurrentPage(nil)
        check(browser.chrome.showPrintPage, "Print opens the card")
        browser.printCurrentPage(nil)
        try? await Task.sleep(for: .milliseconds(600))
        check(browser.chrome.showPrintPage && window.attachedSheet == nil && window.sheets.isEmpty, "a second Print doesn't stack another, and no sheet opens")
        check(panels() == before, "no print panel of its own")
        browser.savePageAs(nil)
        check(browser.chrome.showSavePage && !browser.chrome.showPrintPage, "Save Page replaces the Print card rather than stacking")
        browser.chrome.showSavePage = false
        browser.printCurrentPage(nil)
        check(browser.chrome.showPrintPage && !browser.chrome.showSavePage, "Print replaces Save Page")
        browser.chrome.showPrintPage = false

        // The pages.
        func render(_ options: PrintOptions) async -> PrintJob? {
            guard let job = browser.printJob() else { return nil }
            job.render(options)
            return await wait(40) { job.phase != .rendering } ? job : nil
        }
        func size(_ job: PrintJob?, page: Int = 0) -> CGSize? { job?.document?.page(at: page)?.bounds(for: .mediaBox).size }
        func near(_ a: CGFloat?, _ b: CGFloat) -> Bool { a.map { abs($0 - b) < 2 } ?? false }

        var options = PrintOptions()
        options.layout.paper = .letter
        let portrait = await render(options)
        check(portrait?.phase == .ready && (portrait?.selectedPages ?? 0) > 1, "the preview renders pages (\(portrait?.selectedPages ?? 0))")
        check(near(size(portrait)?.width, 612) && near(size(portrait)?.height, 792), "letter pages are 612 × 792 points")
        check(portrait?.document?.string?.contains("Print fixture") == true, "the pages hold the page's text")

        options.layout.landscape = true
        let landscape = await render(options)
        check(landscape?.phase == .ready && (size(landscape)?.width ?? 0) > (size(landscape)?.height ?? 1), "landscape makes pages wider than tall")
        check(near(size(landscape)?.width, 792) && near(size(landscape)?.height, 612), "landscape letter is 792 × 612 points")

        options.layout.landscape = false
        options.layout.paper = .a4
        let a4 = await render(options)
        check(near(size(a4)?.width, 595.28) && near(size(a4)?.height, 841.89), "A4 pages are 595 × 842 points")
        options.layout.paper = .legal
        let legal = await render(options)
        check(near(size(legal)?.height, 1008), "US Legal pages are 1008 points tall")

        if engine.scalesPrints {
            options.layout.paper = .letter
            options.layout.scalePercent = 50
            let small = await render(options)
            options.layout.scalePercent = 200
            let large = await render(options)
            check((large?.sourcePages ?? 0) > (small?.sourcePages ?? 99), "a larger scale takes more pages (\(small?.sourcePages ?? 0) at 50%, \(large?.sourcePages ?? 0) at 200%)")
            options.layout.scalePercent = 100
        }
        if engine.printsBackgroundChoice {
            options.layout.paper = .letter
            options.layout.backgrounds = false
            let plain = await render(options)
            options.layout.backgrounds = true
            let colored = await render(options)
            check(plain?.data != nil && plain?.data != colored?.data, "backgrounds change the pages")
        }

        // Finishing: headers and footers, and the page range.
        options.layout.paper = .letter
        guard let job = await render(options), job.phase == .ready else { return check(false, "the pages draw again") }
        check(job.document?.string?.contains("Page 1 of") == false, "no headers and footers by default")
        options.headersAndFooters = true
        job.finish(options)
        check(await wait(10) { job.document?.string?.contains("Page 1 of") == true }, "headers and footers put the page number in the margin")
        let text = job.document?.string ?? ""
        check(text.contains("Print fixture") && text.contains("127.0.0.1"), "…with the title and address")
        let total = job.sourcePages
        options.pages = "2"
        job.finish(options)
        check(await wait(10) { job.selectedPages == 1 }, "a page range keeps only those pages")
        check(job.document?.string?.contains("Page 2 of \(total)") == true, "…and numbers them as in the whole document")
        options.pages = "1-\(total + 5)"
        job.finish(options)
        check(await wait(10) { job.selectedPages == total } && job.problem == nil, "pages past the end are ignored")
        options.pages = "nonsense"
        job.finish(options)
        check(job.problem != nil && job.selectedPages == total, "text that isn't pages says so and keeps the pages")
        options.pages = "\(total + 1)"
        job.finish(options)
        check(job.problem != nil, "a range with no page in the document says so")
        options.pages = ""
        job.finish(options)
        check(await wait(10) { job.problem == nil && job.phase == .ready }, "clearing the range prints every page again")

        // Printing from the card: the job goes out with no panel, and the system panel is a single sheet.
        guard let document = job.document, let data = job.data else { return check(false, "there are pages to print") }
        check(PDFDocument(data: data)?.pageCount == document.pageCount, "Save as PDF writes the pages the preview shows")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("print-check-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        options.copies = 2
        let started = PagePrinter.print(document, options: options, title: "Print fixture", panel: false, saveTo: file, in: window)
        check(started, "Print starts a job")
        check(await wait(20) { PDFDocument(url: file)?.pageCount == document.pageCount }, "the job holds the pages, from a PDFKit print operation configured from the card")
        check(window.attachedSheet == nil && panels() == before, "printing opens no sheet and no panel")
        check(browser.printDocument(document, options: options, panel: true), "Show System Dialog opens macOS's print panel")
        check(await wait(10) { window.attachedSheet != nil }, "…as a sheet on the tab's window")
        let sheet = window.attachedSheet
        check(!browser.printDocument(document, options: options, panel: true) && !browser.printDocument(document, options: options, panel: false),
              "another print is refused while one is open")
        try? await Task.sleep(for: .milliseconds(500))
        check(window.attachedSheet === sheet && window.sheets.count == 1, "no second sheet stacks")
        if let sheet { window.endSheet(sheet, returnCode: .cancel) }
        check(await wait(5) { window.attachedSheet == nil }, "the sheet closes")
    }
}
#endif
