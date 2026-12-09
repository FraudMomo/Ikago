import AppKit

/// The paper sizes the Print card offers (`PrintPageSheet`), as portrait sizes in points.
enum PrintPaper: String, CaseIterable, Identifiable, Sendable {
    case letter, legal, a4, a3, a5
    var id: String { rawValue }

    var title: String {
        switch self {
        case .letter: "US Letter"
        case .legal: "US Legal"
        case .a4: "A4"
        case .a3: "A3"
        case .a5: "A5"
        }
    }

    var size: CGSize {
        switch self {
        case .letter: CGSize(width: 612, height: 792)
        case .legal: CGSize(width: 612, height: 1008)
        case .a4: CGSize(width: 595.28, height: 841.89)
        case .a3: CGSize(width: 841.89, height: 1190.55)
        case .a5: CGSize(width: 419.53, height: 595.28)
        }
    }

    /// Letter where the Mac measures in inches, A4 elsewhere.
    static var regional: PrintPaper { Locale.current.measurementSystem == .us ? .letter : .a4 }
}

/// What changes the pages themselves, so the engine lays the page out again when one of these changes
/// (`WebTab.exportPDF`). Headers, footers and the page range are applied afterwards (`PrintPDF.finish`).
struct PrintLayout: Equatable, Sendable {
    var landscape = false
    var paper = PrintPaper.regional
    /// Chromium only (`BrowserEngine.scalesPrints`): 100 lays the page out at the paper's width.
    var scalePercent = 100
    /// Chromium only (`BrowserEngine.printsBackgroundChoice`): WebKit always prints what the page shows.
    var backgrounds = true

    /// The page's margin on every side, in points: room for the headers and footers too.
    static let margin: CGFloat = 36
    /// Pages as Save Page makes them.
    static let standard = PrintLayout()
    /// The scales the Print card offers.
    static let scales = [50, 75, 90, 100, 125, 150, 200]

    /// The paper as it lies, in points.
    var pageSize: CGSize {
        landscape ? CGSize(width: paper.size.height, height: paper.size.width) : paper.size
    }
    /// The area inside the margins.
    var contentSize: CGSize { CGSize(width: pageSize.width - 2 * Self.margin, height: pageSize.height - 2 * Self.margin) }
}

/// The card's choices: the layout, and what is done to the pages after the engine draws them or to the print job.
struct PrintOptions: Equatable {
    var layout = PrintLayout()
    var headersAndFooters = false
    /// Which pages: empty for all, or "1–3, 5" (`PrintPageRange`).
    var pages = ""
    /// The printer's name; empty for the Mac's default.
    var printer = ""
    var copies = 1
}

extension BrowserEngine {
    /// Chromium prints at a scale of the person's choice; WebKit's pages are cut from the page as it is laid out in the
    /// window, so they only fit its width.
    var scalesPrints: Bool { self == .chromium }
    /// Chromium can leave backgrounds out; WebKit draws what the window shows.
    var printsBackgroundChoice: Bool { self == .chromium }
}

/// Pages typed as "1–3, 5". Page numbers start at 1; anything else is invalid. A number too large to count is only
/// big, so the page is simply not there (`pages(count:)`), and a range runs low to high.
enum PrintPageRange: Equatable {
    case all
    case ranges([ClosedRange<Int>])
    case invalid

    /// Numbers past this are the same as this: far more pages than any document has.
    private static let limit = 1_000_000

    static func parse(_ text: String) -> PrintPageRange {
        if text.allSatisfy(\.isWhitespace) { return .all }
        var ranges: [ClosedRange<Int>] = []
        for part in text.split(whereSeparator: { $0 == "," || $0 == ";" }) {
            let bounds = part.split(omittingEmptySubsequences: false, whereSeparator: { "-–—".contains($0) })
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard bounds.count <= 2, let first = number(bounds[0]), let last = bounds.count == 2 ? number(bounds[1]) : first,
                  first <= last
            else { return .invalid }
            ranges.append(first...last)
        }
        return ranges.isEmpty ? .invalid : .ranges(ranges)
    }

    private static func number(_ text: String) -> Int? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let value = Int(text) ?? limit
        return value >= 1 ? min(value, limit) : nil
    }

    /// The pages of a document of `count` pages that this selects, in order, once each. Numbers past the end are ignored.
    func pages(count: Int) -> [Int] {
        guard count > 0 else { return [] }
        switch self {
        case .all: return Array(1...count)
        case .invalid: return []
        case .ranges(let ranges):
            var chosen = Set<Int>()
            for range in ranges where range.lowerBound <= count { chosen.formUnion(range.lowerBound...min(range.upperBound, count)) }
            return chosen.sorted()
        }
    }
}
