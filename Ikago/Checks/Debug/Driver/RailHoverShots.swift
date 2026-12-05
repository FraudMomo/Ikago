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
        guard let parent = c.window, let image = stack(parent) else { print("IKTEST railshot no-image"); return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// Compose only the browser and its visible children. Including windows below the overlay also captures other apps.
    private static func stack(_ parent: NSWindow, rect: CGRect = .null) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let screen = NSScreen.screens.first else { return nil }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        let bounds = rect.isNull ? CGRect(x: parent.frame.minX, y: screen.frame.maxY - parent.frame.maxY,
                                          width: parent.frame.width, height: parent.frame.height) : rect
        func image(_ window: NSWindow) -> CGImage? {
            guard window.windowNumber > 0 else { return nil }
            return capture(bounds, CGWindowListOption.optionIncludingWindow.rawValue, UInt32(window.windowNumber), 1 | 8)?.takeRetainedValue()
        }
        guard let base = image(parent),
              let context = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let target = CGRect(x: 0, y: 0, width: base.width, height: base.height)
        context.draw(base, in: target)
        for child in parent.childWindows ?? [] where child.isVisible && child.alphaValue > 0 {
            if let overlay = image(child) { context.draw(overlay, in: target) }
        }
        return context.makeImage()
    }

    /// `railhoverat:<points from the rail's top>|off[,<png>]`: the pretend pointer on the rail, then a picture of the result.
    static func point(_ arg: String, _ c: BrowserWindowController) async {
        let model = c.chrome.rail
        let parts = arg.split(separator: ",", maxSplits: 1).map(String.init)
        if parts.first == "off" {
            model.pretendPointer = .some(nil)
        } else if let surface = model.surface, let rect = surface.windowRect, let effect = c.state.browserPreferences.railHoverEffect {
            model.pretendPointer = .some(NSPoint(x: rect.midX, y: rect.maxY - (Double(parts.first ?? "") ?? 100)))
            model.startForCheck(rail: surface, effect: effect)
        }
        try? await Task.sleep(for: .milliseconds(900))
        if parts.count > 1 { save(c, to: parts[1]) }
        print("IKTEST railhoverat phase=\(model.phase) hovered=\(model.hovered.map { "\($0.key.kind) \(Int($0.tile.midY))" } ?? "none") neighbours=\(model.neighbours.count)")
    }

    /// `railcloseprobe:<points from the rail's top>,<folder>`: Magnify opens there, the pointer leaves, and the rail is
    /// captured from the browser and its child windows over
    /// and over until it has closed; each picture is saved as <n>.png, with its time and the machine's state printed.
    static func closeProbe(_ arg: String, _ c: BrowserWindowController) async {
        let parts = arg.split(separator: ",", maxSplits: 1).map(String.init)
        guard parts.count == 2, let window = c.window, let y = Double(parts[0]) else { return }
        let model = c.chrome.rail
        await point(parts[0], c)
        guard let overlay = NSApp.windows.first(where: { $0.parent === window }), let rail = model.surface?.windowRect,
              let screen = NSScreen.screens.first else { print("IKTEST railcloseprobe none"); return }
        // The rail around the pointer's tile, in global screen coordinates from the top.
        let top = screen.frame.maxY - (window.frame.minY + rail.maxY - y) - 80
        let rect = CGRect(x: window.frame.minX + rail.minX, y: top, width: rail.width + 200, height: 160)
        model.pretendPointer = .some(nil)
        await record(rect: rect, overlay: overlay, model: model, seconds: 1.4, to: parts[1])
    }

    /// `railwatch:<seconds>,<folder>`: the whole rail and what Magnify draws beside it captured from Ikago’s own windows,
    /// over and over while a real pointer is used, with the machine's state for each picture.
    static func watch(_ arg: String, _ c: BrowserWindowController) async {
        let parts = arg.split(separator: ",", maxSplits: 1).map(String.init)
        guard parts.count == 2, let window = c.window, let seconds = Double(parts[0]) else { return }
        let model = c.chrome.rail
        // The overlay window is made as the pointer first reaches the rail.
        var overlay: NSWindow?
        for _ in 0..<600 where overlay == nil {
            overlay = NSApp.windows.first { $0.parent === window }
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard let overlay, let rail = model.surface?.windowRect, let screen = NSScreen.screens.first else { print("IKTEST railwatch none"); return }
        let rect = CGRect(x: window.frame.minX + rail.minX, y: screen.frame.maxY - (window.frame.minY + rail.maxY), width: rail.width + 260, height: rail.height)
        await record(rect: rect, overlay: overlay, model: model, seconds: seconds, to: parts[1])
    }

    private static func record(rect: CGRect, overlay: NSWindow, model: RailHoverModel, seconds: Double, to folder: String) async {
        guard let parent = overlay.parent else { return }
        let start = CACurrentMediaTime()
        var n = 0
        while CACurrentMediaTime() - start < seconds {
            try? await Task.sleep(for: .milliseconds(2))
            guard let image = stack(parent, rect: rect) else { continue }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(n).png"))
            print("IKTEST railcloseprobe \(n) t=\(Int((CACurrentMediaTime() - start) * 1000)) phase=\(String(describing: model.phase).prefix(8)) hovered=\(model.hovered.map { Int($0.tile.midY) } ?? 0) covered=\(model.covered) alpha=\(overlay.alphaValue)")
            n += 1
        }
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
