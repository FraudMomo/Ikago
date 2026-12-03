import AppKit
import SwiftUI

/// The Agents group's own color: a soft rainbow from warm orange through pink, purple and blue to teal, read left to
/// right. Wherever a group's color shows, the Agents group shows this instead (Top Tabs chip and line, the sidebar's
/// title, pill and card). A group drawn piece by piece takes each piece's `slice`, so the pieces read as one rainbow.
enum AgentsGradient {
    private struct Stop { let red: Double, green: Double, blue: Double }

    /// Orange, pink, purple, blue, teal: saturated but not neon, so white text and tints read on light and dark windows.
    private static let stops: [Stop] = [
        Stop(red: 0.97, green: 0.46, blue: 0.17),
        Stop(red: 0.93, green: 0.29, blue: 0.56),
        Stop(red: 0.65, green: 0.36, blue: 0.91),
        Stop(red: 0.29, green: 0.49, blue: 0.94),
        Stop(red: 0.12, green: 0.71, blue: 0.65),
    ]

    private static func rgb(at fraction: Double) -> Stop {
        let position = min(max(fraction, 0), 1) * Double(stops.count - 1)
        let lower = min(Int(position), stops.count - 2)
        let t = position - Double(lower)
        let a = stops[lower], b = stops[lower + 1]
        return Stop(red: a.red + (b.red - a.red) * t, green: a.green + (b.green - a.green) * t, blue: a.blue + (b.blue - a.blue) * t)
    }

    private static func color(at fraction: Double) -> Color {
        let value = rgb(at: fraction)
        return Color(.sRGB, red: value.red, green: value.green, blue: value.blue)
    }

    /// The whole rainbow.
    static let gradient = Gradient(colors: stops.map { Color(.sRGB, red: $0.red, green: $0.green, blue: $0.blue) })

    /// The whole rainbow across a shape, leading to trailing.
    static var linear: LinearGradient { LinearGradient(gradient: gradient, startPoint: .leading, endPoint: .trailing) }

    /// The whole rainbow down a shape, for a thin bar along a pill's edge (across 3 pt it would show one color).
    static var vertical: LinearGradient { LinearGradient(gradient: gradient, startPoint: .top, endPoint: .bottom) }

    /// The part of the rainbow between two fractions (0 to 1) of it, across a shape's width: a piece of a group that
    /// spans `from` to `to` of the group's width shows exactly its part, so its neighbours' pieces meet it in color.
    static func slice(_ from: CGFloat, _ to: CGFloat) -> LinearGradient {
        let start = min(max(Double(from), 0), 1)
        let end = max(min(Double(to), 1), start + 0.0001)
        let inner = (1..<(stops.count - 1)).map { Double($0) / Double(stops.count - 1) }.filter { $0 > start && $0 < end }
        let points = [start] + inner + [end]
        let span = max(end - start, 0.0001)
        let list = points.map { Gradient.Stop(color: color(at: $0), location: ($0 - start) / span) }
        return LinearGradient(stops: list, startPoint: .leading, endPoint: .trailing)
    }

    /// The rainbow for AppKit drawing (the sidebar's cards), at one opacity.
    static func nsGradient(alpha: CGFloat = 1) -> NSGradient {
        let colors = stops.map { NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: alpha) }
        return NSGradient(colors: colors) ?? NSGradient(starting: colors[0], ending: colors[colors.count - 1])!
    }
}
