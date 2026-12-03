import AppKit
import CoreText
import SwiftUI

extension View {
    /// One line that shows as much as fits and fades out at its trailing edge, instead of ending in "…". Short text is
    /// drawn as is.
    func fadeTruncated(fade: CGFloat = 18) -> some View { modifier(FadeTruncation(fade: fade)) }
}

private struct FadeTruncation: ViewModifier {
    let fade: CGFloat
    /// The text's own width and the room it has; the fade shows only while the first is larger.
    @State private var natural: CGFloat = 0
    @State private var available: CGFloat = 0

    func body(content: Content) -> some View {
        let overflows = natural > available + 0.5 && available > 0
        content
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { natural = $0 }
            // A zero minimum, or the frame grows to the text's own width and nothing is clipped; never wider than the
            // text, so it hugs it like plain text (callers that want the row's width add their own frame).
            .frame(minWidth: 0, maxWidth: natural > 0 ? natural : .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
            .clipped()
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: overflows ? max(0, 1 - fade / max(available, 1)) : 1),
                                       .init(color: overflows ? .clear : .black, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
    }
}

/// Text in at most two lines that, when it needs more, fills the second line and fades it out at its trailing edge
/// instead of ending in "…". The first line breaks where the text would (measured with Core Text in the same font);
/// the rest runs on as one fading line.
struct TwoLineFadingText: View {
    let text: String
    let size: CGFloat
    @State private var width: CGFloat = 0

    var body: some View {
        Group {
            if let lines = Self.split(text, size: size, width: width) {
                VStack(spacing: 0) {
                    Text(lines.first).lineLimit(1).fixedSize()
                    Text(lines.rest).fadeTruncated()
                }
            } else {
                Text(text).lineLimit(2)
            }
        }
        .font(.system(size: size))
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// The first line and the rest, when the text takes more than two lines at `width`; nil when it fits.
    static func split(_ text: String, size: CGFloat, width: CGFloat) -> (first: String, rest: String)? {
        guard width > 0, !text.isEmpty else { return nil }
        let string = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size)])
        let setter = CTFramesetterCreateWithAttributedString(string)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0),
                                             CGPath(rect: CGRect(x: 0, y: 0, width: width, height: 10_000), transform: nil), nil)
        guard let lines = CTFrameGetLines(frame) as? [CTLine], lines.count > 2 else { return nil }
        let range = CTLineGetStringRange(lines[0])
        let ns = text as NSString
        let end = min(ns.length, max(0, range.location + range.length))
        let first = ns.substring(to: end).trimmingCharacters(in: .whitespaces)
        let rest = ns.substring(from: end).trimmingCharacters(in: .whitespaces)
        return first.isEmpty || rest.isEmpty ? nil : (first, rest)
    }
}
