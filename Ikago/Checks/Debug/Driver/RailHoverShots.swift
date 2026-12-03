#if DEBUG
import AppKit
import Darwin

/// Looking at the icon sidebar's hover effects without a real pointer: sample tabs with sharp icons of two kinds, a
/// pretend pointer on a tile, and the browser window with the effects' window over it saved as one picture.
@MainActor
enum RailHoverShots {
    /// `railseed:<tabs>`: that many tabs whose icons are cached (a 64 px icon and a 16 px one, alternating), so the rail
    /// has real bitmaps to scale, never a network request.
    static func seed(_ count: Int, _ c: BrowserWindowController) {
        for index in 0..<count {
            let big = index % 2 == 0
            let pixels = big ? 64 : 16
            let icon = URL(string: "https://icons.invalid/rail-\(index).png")!
            let image = glyph(index: index, pixels: pixels)
            if let data = NSBitmapImageRep(data: image.tiffRepresentation ?? Data())?.representation(using: .png, properties: [:]) {
                FaviconCache.shared.storeCached(image, data: data, key: icon.absoluteString)
            }
            if let tab = c.state.newTab(url: "about:blank#rail-\(index)", select: index == 0) { tab.faviconURL = icon; tab.title = "Sample site number \(index + 1)" }
        }
    }

    /// A rounded square with a ring and a cross hair: edges that show blur at once.
    private static func glyph(index: Int, pixels: Int) -> NSImage {
        let hue = CGFloat(index % 7) / 7
        let size = CGFloat(pixels)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(hue: hue, saturation: 0.75, brightness: 0.9, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: size, height: size), xRadius: size * 0.22, yRadius: size * 0.22).fill()
        NSColor.white.setStroke()
        let ring = NSBezierPath(ovalIn: NSRect(x: size * 0.2, y: size * 0.2, width: size * 0.6, height: size * 0.6))
        ring.lineWidth = max(1, size / 12)
        ring.stroke()
        let bar = NSBezierPath()
        bar.move(to: NSPoint(x: size * 0.5, y: size * 0.12)); bar.line(to: NSPoint(x: size * 0.5, y: size * 0.88))
        bar.move(to: NSPoint(x: size * 0.12, y: size * 0.5)); bar.line(to: NSPoint(x: size * 0.88, y: size * 0.5))
        bar.lineWidth = max(1, size / 24)
        bar.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: NSSize(width: size, height: size))
        image.addRepresentation(rep)
        return image
    }

    /// The browser window with the effects' window lying over it, as one image at the display's scale: each window's own
    /// image (no permission needed), the second drawn over the first.
    static func save(_ c: BrowserWindowController, to path: String) {
        guard let parent = c.window else { return }
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        func image(_ window: NSWindow) -> CGImage? { capture(.null, 8, UInt32(window.windowNumber), 1 | 8)?.takeRetainedValue() }
        guard let base = image(parent) else { print("IKTEST railshot no-image"); return }
        let overlays = NSApp.windows.filter { $0.parent === parent && $0.isVisible && $0.alphaValue > 0 }
        let width = base.width, height = base.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.draw(base, in: CGRect(x: 0, y: 0, width: width, height: height))
        for overlay in overlays { if let extra = image(overlay) { context.draw(extra, in: CGRect(x: 0, y: 0, width: width, height: height)) } }
        guard let composed = context.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: composed).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// `railhoverat:<points from the rail's top>|off[,<png>]`: the pretend pointer on the rail, then a picture of the result.
    static func point(_ arg: String, _ c: BrowserWindowController) async {
        let model = c.chrome.rail
        let parts = arg.split(separator: ",", maxSplits: 1).map(String.init)
        if parts.first == "off" {
            model.pretendPointer = .some(nil)
        } else if let surface = model.surface, let rect = surface.windowRect, let effect = c.state.browserPreferences.railHover {
            model.pretendPointer = .some(NSPoint(x: rect.midX, y: rect.maxY - (Double(parts.first ?? "") ?? 100)))
            model.startForCheck(rail: surface, effect: effect)
        }
        try? await Task.sleep(for: .milliseconds(900))
        if parts.count > 1 { save(c, to: parts[1]) }
        print("IKTEST railhoverat phase=\(model.phase) hovered=\(model.hovered.map { "\($0.key.kind) \(Int($0.tile.midY))" } ?? "none") neighbours=\(model.neighbours.count)")
    }

    /// `tooltipprobe:<layout name>`: a synthetic pointer rests on a recorded control; prints the help tips that open
    /// (the system's own tip windows) after the platform's delay.
    static func tooltip(_ key: String, _ c: BrowserWindowController) async {
        guard let frame = LayoutChecks.frames[key.replacingOccurrences(of: "+active", with: "").replacingOccurrences(of: "control:", with: "")], let window = c.window, let content = window.contentView else {
            print("IKTEST tooltip \(key) no-frame")
            return
        }
        if key.hasSuffix("+active") { NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); try? await Task.sleep(for: .milliseconds(300)) }
        var control: NSView?
        if key.hasPrefix("control") {
            let view = NSView(frame: NSRect(x: frame.midX - 20, y: content.bounds.height - frame.midY - 20, width: 40, height: 40))
            view.toolTip = "Control tip"
            content.addSubview(view)
            control = view
        }
        defer { control?.removeFromSuperview() }
        let point = content.convert(NSPoint(x: frame.midX, y: content.isFlipped ? frame.midY : content.bounds.height - frame.midY), to: nil)
        for step in 0..<6 {
            let at = NSPoint(x: point.x + CGFloat(step % 2), y: point.y)
            if let event = NSEvent.mouseEvent(with: .mouseMoved, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) {
                window.sendEvent(event)
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(1800))
        func texts(_ view: NSView) -> [String] {
            var found: [String] = []
            if let field = view as? NSTextField { found.append(field.stringValue) }
            for sub in view.subviews { found += texts(sub) }
            return found
        }
        let tips = NSApp.windows.filter { "\(type(of: $0))".contains("ToolTip") && $0.isVisible }
        print("IKTEST tooltip \(key) active=\(NSApp.isActive) key=\(window.isKeyWindow) tips=\(tips.map { ($0.contentView.map(texts) ?? []) })")
    }
}
#endif
