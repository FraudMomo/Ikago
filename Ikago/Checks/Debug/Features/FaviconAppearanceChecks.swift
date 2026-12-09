#if DEBUG
import AppKit

/// Light and dark icons: SVG color-scheme styles, a site's per-mode `<link>`s, and per-mode remembered icons.
@MainActor
enum FaviconAppearanceChecks {
    static func run(_ browser: BrowserWindowController) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST faviconappearance \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        let cache = FaviconCache.shared
        let saved = cache.dark
        defer { cache.dark = saved }

        // SVG: macOS ignores prefers-color-scheme, so the text is resolved for the mode before decoding.
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><style>rect{fill:#ff0000}\
        @media (prefers-color-scheme: dark){rect{fill:#00ff00}}</style><rect width="16" height="16"/></svg>
        """
        func green(_ image: NSImage?) -> Bool? {
            guard let image, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let color = NSBitmapImageRep(cgImage: cg).colorAt(x: cg.width / 2, y: cg.height / 2)?.usingColorSpace(.deviceRGB)
            return color.map { $0.greenComponent > $0.redComponent + 0.2 }
        }
        let data = Data(svg.utf8)
        check(green(FaviconCache.decode(data, dark: true)) == true, "SVG draws its dark style in dark mode")
        check(green(FaviconCache.decode(data, dark: false)) == false, "SVG draws its light style in light mode")
        let nested = FaviconCache.resolvingColorScheme("a@media (prefers-color-scheme: light){b{c}}d@media print{e}", dark: true)
        check(nested == "ad@media print{e}", "only color-scheme blocks are resolved, other @media rules stay")

        // SVG with fill="none" on <svg> and :root fill in <style> (CoreSVG ignores :root/<svg> rules unless inlined).
        func centerPixel(_ image: NSImage?) -> (luma: Double, alpha: Double)? {
            guard let image, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let color = NSBitmapImageRep(cgImage: cg).colorAt(x: cg.width / 2, y: cg.height / 2)?.usingColorSpace(.deviceRGB) else { return nil }
            let luma = 0.2126 * Double(color.redComponent) + 0.7152 * Double(color.greenComponent) + 0.0722 * Double(color.blueComponent)
            return (luma, Double(color.alphaComponent))
        }
        let rootSVG = Data("""
        <!-- leading comment -->
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16" fill="none">
          <style>
            :root { fill: #000; }
            @media (prefers-color-scheme: dark) { :root { fill: #fff; } }
          </style>
          <path d="M0 0 H16 V16 H0 Z"/>
        </svg>
        """.utf8)
        let rootLight = centerPixel(FaviconCache.decode(rootSVG, dark: false))
        let rootDark = centerPixel(FaviconCache.decode(rootSVG, dark: true))
        check(rootLight.map { $0.alpha > 0.9 && $0.luma < 0.1 } == true, ":root SVG with fill=none draws opaque dark in light mode")
        check(rootDark.map { $0.alpha > 0.9 && $0.luma > 0.9 } == true, ":root SVG with fill=none draws opaque light in dark mode")

        let lightDarkSVG = Data("""
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" fill="none">
          <style>rect { fill: light-dark(#000, #fff); }</style>
          <rect width="16" height="16"/>
        </svg>
        """.utf8)
        let ldLight = centerPixel(FaviconCache.decode(lightDarkSVG, dark: false))
        let ldDark = centerPixel(FaviconCache.decode(lightDarkSVG, dark: true))
        check(ldLight.map { $0.alpha > 0.9 && $0.luma < 0.1 } == true, "light-dark() SVG draws dark in light mode")
        check(ldDark.map { $0.alpha > 0.9 && $0.luma > 0.9 } == true, "light-dark() SVG draws light in dark mode")

        // Monochrome icons without color-scheme rules adapt contrast in dark mode; colorful icons stay untouched.
        let monoBlackSVG = Data("""
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect width="16" height="16" fill="#111111"/></svg>
        """.utf8)
        let monoLight = centerPixel(FaviconCache.decode(monoBlackSVG, dark: false))
        let monoDark = centerPixel(FaviconCache.decode(monoBlackSVG, dark: true))
        check(monoLight.map { $0.alpha > 0.9 && $0.luma < 0.15 } == true, "monochrome dark icon stays dark in light mode")
        check(monoDark.map { $0.alpha > 0.9 && $0.luma > 0.85 } == true, "monochrome dark icon adapts to light in dark mode")

        let colorfulSVG = Data("""
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect width="16" height="16" fill="#0088ff"/></svg>
        """.utf8)
        let colorfulPixel: NSColor? = {
            guard let img = FaviconCache.decode(colorfulSVG, dark: true),
                  let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            return NSBitmapImageRep(cgImage: cg).colorAt(x: cg.width / 2, y: cg.height / 2)?.usingColorSpace(.deviceRGB)
        }()
        check(colorfulPixel.map { $0.blueComponent > $0.redComponent + 0.5 } == true,
              "colorful icon is not inverted in dark mode")

        // A site offering an icon per mode: the picker follows Ikago's mode.
        let file = SessionStore.testDirectory.appending(path: "favicon-modes.html")
        let html = """
        <!doctype html><title>Modes</title>
        <link rel="icon" href="https://modes.invalid/light.png" media="(prefers-color-scheme: light)">
        <link rel="icon" href="https://modes.invalid/dark.png" media="(prefers-color-scheme: dark)">
        <link rel="icon" href="https://modes.invalid/plain.png">
        """
        try? html.write(to: file, atomically: true, encoding: .utf8)
        browser.open(file.absoluteString, inNewTab: true)
        try? await Task.sleep(for: .milliseconds(700))
        if let page = browser.activeController?.page {
            let darkPick = try? await page.evaluate(FaviconScript.pick(dark: true)) as? [String]
            let lightPick = try? await page.evaluate(FaviconScript.pick(dark: false)) as? [String]
            check(darkPick?.first == "https://modes.invalid/dark.png", "dark mode picks the site's dark icon")
            check(lightPick?.first == "https://modes.invalid/light.png", "light mode picks the site's light icon")
            check(lightPick?.last == "https://modes.invalid/dark.png", "the page names the other mode's icon too")
            if let id = browser.state.activeTabID { browser.closeTab(id) }
        } else { check(false, "fixture page opens") }

        // A site offering several sizes: the sharpest one is picked (icons are drawn up to 28 pt, 2x), a vector one first.
        let sizesFile = SessionStore.testDirectory.appending(path: "favicon-sizes.html")
        let sizes = """
        <!doctype html><title>Sizes</title>
        <link rel="icon" href="https://sizes.invalid/16.png" sizes="16x16">
        <link rel="icon" href="https://sizes.invalid/192.png" sizes="192x192">
        <link rel="icon" href="https://sizes.invalid/32.png" sizes="32x32">
        """
        try? sizes.write(to: sizesFile, atomically: true, encoding: .utf8)
        browser.open(sizesFile.absoluteString, inNewTab: true)
        try? await Task.sleep(for: .milliseconds(700))
        if let page = browser.activeController?.page {
            let pick = try? await page.evaluate(FaviconScript.pick(dark: false)) as? [String]
            check(pick?.first == "https://sizes.invalid/192.png", "the page's largest icon is picked")
            if let id = browser.state.activeTabID { browser.closeTab(id) }
        } else { check(false, "sizes fixture page opens") }

        // Remembered icons are kept per mode, so switching modes never shows the other mode's icon.
        let page = "https://mode-cache.invalid/\(UUID())"
        func icon(_ color: NSColor) -> (NSImage, Data) {
            let image = NSImage(size: NSSize(width: 16, height: 16))
            image.lockFocus(); color.setFill(); NSRect(x: 0, y: 0, width: 16, height: 16).fill(); image.unlockFocus()
            return (image, NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!)
        }
        let light = URL(string: page + "/light.png")!, dark = URL(string: page + "/dark.png")!
        let (lightImage, lightData) = icon(.red), (darkImage, darkData) = icon(.green)
        cache.storeCached(lightImage, data: lightData, key: light.absoluteString, dark: false)
        cache.storeCached(darkImage, data: darkData, key: dark.absoluteString, dark: true)
        _ = await cache.image(pageURL: page, iconURL: light, dark: false)
        _ = await cache.image(pageURL: page, iconURL: dark, dark: true)
        check(green(cache.cachedImage(pageURL: page, iconURL: light, dark: true)) == true,
              "dark mode shows the page's dark icon even when the tab last reported its light one")
        check(green(cache.cachedImage(pageURL: page, iconURL: dark, dark: false)) == false,
              "light mode shows the page's light icon even when the tab last reported its dark one")

        // A page reports both icons: the other mode's is kept for it, so a tab asleep through a switch shows it.
        let sleeper = "https://mode-sleep.invalid/\(UUID().uuidString)"
        let lightIcon = URL(string: sleeper + "/light.png")!, darkIcon = URL(string: sleeper + "/dark.png")!
        cache.storeCached(lightImage, data: lightData, key: lightIcon.absoluteString, dark: false)
        cache.storeCached(darkImage, data: darkData, key: darkIcon.absoluteString, dark: true)
        cache.dark = false
        browser.open(sleeper, inNewTab: true)
        try? await Task.sleep(for: .milliseconds(500))
        if let controller = browser.activeController, let web = controller.page, controller.tab.url == sleeper {
            controller.webTab(web, didFindFavicon: lightIcon, otherMode: darkIcon)
            try? await Task.sleep(for: .milliseconds(500))
            check(green(cache.modeImage(pageURL: sleeper, dark: true)) == true && green(cache.modeImage(pageURL: sleeper, dark: false)) == false,
                  "both modes' icons are kept from one visit, so switching needs no page")
            if let id = browser.state.activeTabID { browser.closeTab(id) }
        } else { check(false, "the sleeping-tab fixture opens") }
        print("IKTEST faviconappearancechecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
