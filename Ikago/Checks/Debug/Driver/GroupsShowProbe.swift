#if DEBUG
import AppKit
import SwiftUI

/// Watches the sidebar's groups change as they are drawn (shown again after Tuck Groups Away, folded, unfolded): the
/// window is captured over and over while the change runs, and each capture keeps one column of pixels (the red value
/// of each point down the sidebar). A row's own frame can't say where it is drawn (a row slides in under an animation of
/// its own); the picture does.
@MainActor
enum GroupsShowProbe {
    /// One capture: when it was taken (ms after the change), and the column's red values from the first row asked for.
    struct Sample { let time: Double; let column: [Int] }

    static func record(_ c: BrowserWindowController, doing change: () -> Void, column x: Int, rows: ClosedRange<Int>, captures: Int,
                       saveTo: String? = nil) async -> [Sample] {
        await record(c, doing: change, points: rows.map { (x, $0) }, captures: captures, saveTo: saveTo)
    }

    /// The same along a row: the red value of each point from the left of `columns`, at height `y`.
    static func record(_ c: BrowserWindowController, doing change: () -> Void, row y: Int, columns: ClosedRange<Int>, captures: Int) async -> [Sample] {
        await record(c, doing: change, points: columns.map { ($0, y) }, captures: captures, saveTo: nil)
    }

    private static func record(_ c: BrowserWindowController, doing change: () -> Void, points: [(x: Int, y: Int)], captures: Int,
                               saveTo: String?) async -> [Sample] {
        guard let window = c.window else { return [] }
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return [] }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        let start = CACurrentMediaTime()
        change()
        var samples: [Sample] = []
        for _ in 0..<captures {
            try? await Task.sleep(for: .milliseconds(1))
            guard let image = capture(.null, 8, UInt32(window.windowNumber), 1 | 16)?.takeRetainedValue() else { continue }
            let time = (CACurrentMediaTime() - start) * 1000
            let bitmap = NSBitmapImageRep(cgImage: image)
            if let saveTo { try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: saveTo + "/\(samples.count).png")) }
            let scale = CGFloat(bitmap.pixelsWide) / (window.contentView?.bounds.width ?? 1)
            let values = points.map { point in
                bitmap.colorAt(x: Int(CGFloat(point.x) * scale), y: Int(CGFloat(point.y) * scale)).map { Int(($0.redComponent * 255).rounded()) } ?? -1
            }
            samples.append(Sample(time: time, column: values))
        }
        return samples
    }

    /// The runs of points (as offsets into the column) whose red value is within 2 of `value`.
    static func runs(_ column: [Int], lit value: Int) -> [ClosedRange<Int>] {
        var runs: [ClosedRange<Int>] = []
        var from: Int?
        for (y, red) in column.enumerated() + [(column.count, -1000)] {
            let lit = abs(red - value) <= 2
            if lit, from == nil { from = y }
            if !lit, let begin = from { runs.append(begin...(y - 1)); from = nil }
        }
        return runs
    }
}
#endif
