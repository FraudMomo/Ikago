import AppKit
import CoreText

/// The PDF steps the Print card shares between both engines, on bytes alone so they run off the main thread:
/// WebKit's slices set on paper, then the chosen pages with headers and footers drawn in the margins.
enum PrintPDF {
    /// What the headers and footers say.
    struct Decoration: Sendable {
        var title: String
        var address: String
        var date: String
    }

    /// WebKit: a page `width` CSS pixels wide goes on the paper at this scale (never larger than it is), and each slice of
    /// it is this tall (in CSS pixels) so a slice fills the paper inside its margins.
    static func fit(_ layout: PrintLayout, width: CGFloat) -> (scale: CGFloat, sliceHeight: CGFloat) {
        let scale = min(1, layout.contentSize.width / max(width, 1))
        return (scale, layout.contentSize.height / scale)
    }

    /// WebKit: slices (one-page PDFs, each cut from the top of the next) set one per paper page inside the margins.
    static func compose(slices: [Data], layout: PrintLayout, width: CGFloat) -> Data? {
        let scale = fit(layout, width: width).scale
        let pageBox = CGRect(origin: .zero, size: layout.pageSize)
        let output = NSMutableData()
        guard let consumer = CGDataConsumer(data: output), let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        var pages = 0
        for data in slices {
            guard let slice = firstPage(of: data) else { continue }
            let size = slice.getBoxRect(.mediaBox).size
            let area = CGRect(x: PrintLayout.margin, y: pageBox.height - PrintLayout.margin - size.height * scale,
                              width: size.width * scale, height: size.height * scale)
            context.beginPDFPage([kCGPDFContextMediaBox: pageBox.pdfBoxData] as CFDictionary)
            context.saveGState()
            context.clip(to: CGRect(x: PrintLayout.margin, y: PrintLayout.margin, width: layout.contentSize.width, height: layout.contentSize.height))
            context.concatenate(slice.getDrawingTransform(.mediaBox, rect: area, rotate: 0, preserveAspectRatio: true))
            context.drawPDFPage(slice)
            context.restoreGState()
            context.endPDFPage()
            pages += 1
        }
        context.closePDF()
        return pages > 0 ? output as Data : nil
    }

    static func pageCount(of data: Data) -> Int { document(data)?.numberOfPages ?? 0 }

    /// The pages `numbers` (1-based) of `data`, in order, each with a header and footer when `decoration` is given: the
    /// title and the date above, the address and "Page 2 of 5" below. Nil when `data` isn't a PDF or no page is left.
    static func finish(_ data: Data, pages numbers: [Int], decoration: Decoration?) -> Data? {
        guard let source = document(data) else { return nil }
        let output = NSMutableData()
        guard let consumer = CGDataConsumer(data: output), let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        var written = 0
        for number in numbers {
            guard let page = source.page(at: number) else { continue }
            let box = page.getBoxRect(.mediaBox)
            let turned = page.rotationAngle % 180 != 0
            let area = CGRect(x: 0, y: 0, width: turned ? box.height : box.width, height: turned ? box.width : box.height)
            context.beginPDFPage([kCGPDFContextMediaBox: area.pdfBoxData] as CFDictionary)
            context.saveGState()
            context.concatenate(page.getDrawingTransform(.mediaBox, rect: area, rotate: 0, preserveAspectRatio: true))
            context.drawPDFPage(page)
            context.restoreGState()
            if let decoration { draw(decoration, page: number, of: source.numberOfPages, in: area, to: context) }
            context.endPDFPage()
            written += 1
        }
        context.closePDF()
        return written > 0 ? output as Data : nil
    }

    private static func document(_ data: Data) -> CGPDFDocument? {
        CGDataProvider(data: data as CFData).flatMap { CGPDFDocument($0) }
    }

    private static func firstPage(of data: Data) -> CGPDFPage? { document(data)?.page(at: 1) }

    // MARK: Headers and footers

    private static func draw(_ decoration: Decoration, page: Int, of count: Int, in area: CGRect, to context: CGContext) {
        let inset = PrintLayout.margin
        let width = area.width - 2 * inset
        guard width > 40 else { return }
        let top = area.maxY - inset + 12, bottom = inset - 22
        let number = "Page \(page) of \(count)"
        let date = line(decoration.date), numberLine = line(number)
        let dateWidth = date.map(\.width) ?? 0, numberWidth = numberLine.map(\.width) ?? 0
        // The title and the address take what the date and the page number leave.
        if let title = line(decoration.title, fitting: width - dateWidth - 12) { place(title, x: area.minX + inset, y: top, to: context) }
        if let date { place(date, x: area.maxX - inset - date.width, y: top, to: context) }
        if let address = line(decoration.address, fitting: width - numberWidth - 12) { place(address, x: area.minX + inset, y: bottom, to: context) }
        if let numberLine { place(numberLine, x: area.maxX - inset - numberLine.width, y: bottom, to: context) }
    }

    private struct Line {
        let line: CTLine
        let width: CGFloat
    }

    private static func line(_ text: String, fitting limit: CGFloat = .greatestFiniteMagnitude) -> Line? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 8 else { return nil }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: CTFontCreateUIFontForLanguage(.system, 8, nil) as Any,
            .foregroundColor: CGColor(gray: 0.3, alpha: 1),
        ]
        var line = CTLineCreateWithAttributedString(NSAttributedString(string: trimmed, attributes: attributes))
        if CTLineGetTypographicBounds(line, nil, nil, nil) > limit {
            let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
            guard let shortened = CTLineCreateTruncatedLine(line, limit, .end, token) else { return nil }
            line = shortened
        }
        return Line(line: line, width: CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private static func place(_ line: Line, x: CGFloat, y: CGFloat, to context: CGContext) {
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line.line, context)
    }
}

private extension CGRect {
    /// A page box as the PDF context takes it (`kCGPDFContextMediaBox`).
    var pdfBoxData: CFData {
        var box = self
        return withUnsafeBytes(of: &box) { Data($0) } as CFData
    }
}
