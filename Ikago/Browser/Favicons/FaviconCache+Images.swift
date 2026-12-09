import AppKit
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Normalize
/// Icons are drawn at 24 pt at most, so anything larger than `maxPixels` is wasted memory and disk.
/// A site can send a 4096 px PNG as its icon, and before this existed the page/site copies were saved as
/// uncompressed TIFF: 58 MB per page, decoded on the main thread at every launch.
extension FaviconCache {
    nonisolated static let maxPixels = 64
    /// Small, already-compact files keep their original bytes (an ICO keeps all its sizes).
    nonisolated static let keepOriginalBytes = 32 * 1024

    /// The bytes to cache and store for an icon: the original when it is small, otherwise a PNG of at most
    /// `maxPixels` on its longest side, rendered by ImageIO without decoding the full image. SVG is text and
    /// stays as it is. Nil when the data isn't an image.
    nonisolated static func normalized(_ data: Data) -> Data? {
        guard isFaviconFormat(data) else { return nil }
        if isSVG(data) { return data }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        let index = largestImage(in: source)
        let (width, height) = pixelSize(source, index)
        if data.count <= keepOriginalBytes, max(width, height) <= maxPixels * 2 { return data }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, thumbnail, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    /// An ICO holds several sizes; the largest gives the sharpest thumbnail.
    nonisolated private static func largestImage(in source: CGImageSource) -> Int {
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return 0 }
        return (0..<count).max { lhs, rhs in
            let a = pixelSize(source, lhs), b = pixelSize(source, rhs)
            return a.0 * a.1 < b.0 * b.1
        } ?? 0
    }

    nonisolated private static func pixelSize(_ source: CGImageSource, _ index: Int) -> (Int, Int) {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        return (properties?[kCGImagePropertyPixelWidth] as? Int ?? 0, properties?[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }

    nonisolated private static func isSVG(_ data: Data) -> Bool {
        let text = String(decoding: data.prefix(1024), as: UTF8.self).drop { $0.isWhitespace || $0 == "\u{FEFF}" }.lowercased()
        return text.hasPrefix("<svg") || text.hasPrefix("<?xml") || text.hasPrefix("<!--")
    }

    /// Shrinks icons saved before normalization existed, off the main thread. Files over the threshold are
    /// opened, reduced and sealed again in place; everything else is only a size check.
    nonisolated static func shrinkStoredFiles(in directory: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for file in files {
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > keepOriginalBytes * 2,
                  let raw = try? Data(contentsOf: file), SealedStorage.isSealed(raw.prefix(8)) else { continue }
            guard let data = try? SealedStorage.open(raw), let small = normalized(data), small.count < data.count,
                  let sealed = try? SealedStorage.seal(small) else {
                // Not an icon we can read or reduce: drop it, the page fetches its icon again.
                try? FileManager.default.removeItem(at: file)
                continue
            }
            try? sealed.write(to: file, options: .atomic)
        }
    }

    /// Icons are never removed one by one as sites leave history, so the folder would only grow: an icon not shown
    /// for `maxUnusedDays` goes, and past `maxStoredFiles` the least recently shown ones do. A page fetches its icon
    /// again when it needs it. Each file's modification date is when it was last read or written (`markUsed`).
    nonisolated static let maxUnusedDays = 120.0, maxStoredFiles = 20_000

    nonisolated static func pruneStoredFiles(in directory: URL, now: Date = Date()) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)) ?? []
        var kept: [(file: URL, used: Date)] = []
        for file in files {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let used = values.contentModificationDate ?? .distantPast
            if now.timeIntervalSince(used) > maxUnusedDays * 86_400 { try? FileManager.default.removeItem(at: file) }
            else { kept.append((file, used)) }
        }
        guard kept.count > maxStoredFiles else { return }
        for entry in kept.sorted(by: { $0.used < $1.used }).prefix(kept.count - maxStoredFiles) {
            try? FileManager.default.removeItem(at: entry.file)
        }
    }

    /// Notes that an icon was shown, at most once a day per file, so pruning keeps it.
    nonisolated static func markUsed(_ file: URL, now: Date = Date()) {
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        guard now.timeIntervalSince(modified) > 86_400 else { return }
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
    }
}

// MARK: - Pages
extension FaviconCache {
    /// Synchronous reads avoid a placeholder frame when SwiftUI recreates a tab tile.
    func cachedImage(for url: URL, dark: Bool? = nil) -> NSImage? {
        readCached(key: url.absoluteString, dark: dark)
    }

    /// The page's icon for this mode first (a site may offer a different one in dark mode), then the icon it last
    /// reported, then the site's, then entries saved before modes existed.
    func cachedImage(pageURL: String, iconURL: URL?, dark: Bool? = nil) -> NSImage? {
        let dark = dark ?? self.dark
        let hasOwn = Self.hasOwnIcon(pageURL)
        if hasOwn, let image = readCached(key: Self.modeKey("page:" + pageURL, dark: dark), dark: dark) { return image }
        if let iconURL, let image = cachedImage(for: iconURL, dark: dark) { return image }
        guard hasOwn else { return nil }
        let site = Self.siteKey(pageURL)
        return readCached(key: Self.modeKey("site:" + site, dark: dark), dark: dark)
            ?? readCached(key: Self.modeKey("page:" + pageURL, dark: !dark), dark: dark)
            ?? readCached(key: Self.modeKey("site:" + site, dark: !dark), dark: dark)
            ?? readCached(key: "page:" + pageURL, dark: dark) ?? readCached(key: "site:" + site, dark: dark)
    }

    /// The icon the page itself reported for this mode, if it did.
    func modeImage(pageURL: String, dark: Bool) -> NSImage? {
        Self.hasOwnIcon(pageURL) ? readCached(key: Self.modeKey("page:" + pageURL, dark: dark), dark: dark) : nil
    }

    func image(pageURL: String, iconURL: URL, persist: Bool = true, dark: Bool? = nil) async -> NSImage? {
        let dark = dark ?? self.dark
        let pageKey = Self.modeKey("page:" + pageURL, dark: dark), icon = iconURL.absoluteString
        // Already remembered for this page with this icon: nothing to fetch, encode or write.
        if persist, storedIcons[pageKey] == icon, let image = memoryImage(pageURL: pageURL, iconURL: iconURL, dark: dark) { return image }
        let previous = cachedImage(pageURL: pageURL, iconURL: iconURL, dark: dark)
        guard let image = await image(for: iconURL, persist: persist, dark: dark) else { return previous }
        // Keep a last-known-good page/site image even when the reported icon URL changes.
        if persist, Self.hasOwnIcon(pageURL), storedIcons[pageKey] != icon,
           let data = originals.object(forKey: icon as NSString).map({ $0 as Data }) {
            // Only the icon's own (already reduced) bytes are stored. Never `tiffRepresentation`: that writes the
            // decoded bitmap uncompressed, which made 58 MB files for one large icon.
            let siteKey = Self.modeKey("site:" + Self.siteKey(pageURL), dark: dark)
            storeCached(image, data: data, key: pageKey, dark: dark)
            if storedIcons[siteKey] != icon { storeCached(image, data: data, key: siteKey, dark: dark) }
            if storedIcons.count >= 4096 { storedIcons.removeAll() }
            storedIcons[pageKey] = icon
            storedIcons[siteKey] = icon
        }
        return image
    }

    /// Only real sites and extension pages remember an icon by address. about:blank and other hostless
    /// pages would otherwise share one "site" and show whatever icon one of them last had.
    static func hasOwnIcon(_ page: String) -> Bool {
        guard let parts = URLComponents(string: page), let host = parts.host, !host.isEmpty else { return false }
        return ["http", "https", "chrome-extension", "webkit-extension"].contains(parts.scheme?.lowercased() ?? "")
    }

    static func siteKey(_ page: String) -> String {
        guard var parts = URLComponents(string: page) else { return page }
        parts.path = ""; parts.query = nil; parts.fragment = nil
        return parts.string ?? page
    }
}

// MARK: - Appearance
/// Light and dark icons. Two things differ by mode: which icon a site offers (`FaviconScript`), and how an SVG icon
/// with `@media (prefers-color-scheme: …)` rules draws. macOS's SVG renderer ignores those rules (it always draws
/// the light version), so the SVG's text is resolved for the mode before decoding. Stored bytes stay as the site
/// sent them; only decoded images and the page/site "last good icon" entries are kept per mode.
extension FaviconCache {
    /// Memory cache key: decoded images can differ by mode, the stored bytes don't.
    func memoryKey(_ key: String, dark: Bool) -> String { dark ? key + "|dark" : key }

    /// The page/site entry for one mode. Entries saved before modes existed have no suffix and are read as a fallback.
    static func modeKey(_ key: String, dark: Bool) -> String { key + (dark ? "|dark" : "|light") }

    /// Whether raw icon bytes are an SVG that explicitly styles itself by `prefers-color-scheme` or `light-dark()`.
    nonisolated static func isColorSchemeSVG(_ data: Data) -> Bool {
        guard let text = String(data: data, encoding: .utf8),
              text.drop(while: { $0.isWhitespace || $0 == "\u{FEFF}" }).first == "<",
              text.range(of: "prefers-color-scheme", options: .caseInsensitive) != nil
                || text.range(of: "light-dark(", options: .caseInsensitive) != nil else { return false }
        return true
    }

    /// Decodes icon bytes for a mode: resolves SVG color-scheme rules and root styles that CoreSVG ignores, then
    /// ensures low-saturation monochrome icons stay legible on dark or light surfaces without altering colorful icons.
    nonisolated static func decode(_ data: Data, dark: Bool) -> NSImage? {
        let base: NSImage?
        if isSVG(data), let text = String(data: data, encoding: .utf8) {
            base = NSImage(data: Data(preparingSVG(text, dark: dark).utf8))
        } else {
            base = NSImage(data: data)
        }
        guard let base else { return nil }
        return adaptMonochromeContrast(base, dark: dark)
    }

    /// If an icon is monochrome (low chroma) and has poor contrast against `dark` (dark ink on dark, or light ink on
    /// light), invert its RGB luminance while preserving alpha. Colorful icons are returned untouched.
    nonisolated static func adaptMonochromeContrast(_ image: NSImage, dark: Bool) -> NSImage {
        let sampleSize = 16
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: sampleSize, height: sampleSize, bitsPerComponent: 8,
                                  bytesPerRow: sampleSize * 4, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let sampleBase = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return image }
        ctx.clear(CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

        let sampleCount = sampleSize * sampleSize * 4
        var opaqueCount = 0
        var alphaSum = 0.0, chromaSum = 0.0, lumaSum = 0.0
        for index in stride(from: 0, to: sampleCount, by: 4) {
            let a = Double(sampleBase[index + 3]) / 255.0
            guard a > 0.16 else { continue }
            opaqueCount += 1
            let r = min(1, Double(sampleBase[index]) / 255.0 / a)
            let g = min(1, Double(sampleBase[index + 1]) / 255.0 / a)
            let b = min(1, Double(sampleBase[index + 2]) / 255.0 / a)
            let chroma = max(r, max(g, b)) - min(r, min(g, b))
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            alphaSum += a
            chromaSum += chroma * a
            lumaSum += luma * a
        }
        guard opaqueCount >= 8, alphaSum > 0 else { return image }
        let avgChroma = chromaSum / alphaSum
        let avgLuma = lumaSum / alphaSum
        let needsInvert = avgChroma < 0.14 && ((dark && avgLuma < 0.28) || (!dark && avgLuma > 0.78))
        guard needsInvert else { return image }

        let width = max(1, cg.width), height = max(1, cg.height)
        guard let renderCtx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                        bytesPerRow: width * 4, space: colorSpace,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let out = renderCtx.data?.assumingMemoryBound(to: UInt8.self) else { return image }
        renderCtx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        renderCtx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        let totalBytes = width * height * 4
        for index in stride(from: 0, to: totalBytes, by: 4) {
            let alpha = out[index + 3]
            guard alpha > 0 else { continue }
            // In premultiplied RGBA, inverting RGB preserves alpha via `alpha - channel`.
            out[index] = alpha &- min(alpha, out[index])
            out[index + 1] = alpha &- min(alpha, out[index + 1])
            out[index + 2] = alpha &- min(alpha, out[index + 2])
        }
        guard let inverted = renderCtx.makeImage() else { return image }
        return NSImage(cgImage: inverted, size: image.size)
    }

    /// Prepares SVG text for macOS CoreSVG: unwraps `@media (prefers-color-scheme: …)` rules, resolves CSS
    /// `light-dark(a, b)` values, and promotes `<style>` rules targeting `:root` or `svg` into the `<svg>` tag's
    /// inline `style` attribute (CoreSVG ignores `<style>` selectors on the root element, which leaves icons with
    /// `<svg fill="none">` completely blank).
    nonisolated static func preparingSVG(_ text: String, dark: Bool) -> String {
        let hasColorScheme = text.range(of: "prefers-color-scheme", options: .caseInsensitive) != nil
        let hasLightDark = text.range(of: "light-dark(", options: .caseInsensitive) != nil
        let hasStyle = text.range(of: "<style", options: .caseInsensitive) != nil
        guard hasColorScheme || hasLightDark || hasStyle else { return text }
        var resolved = hasColorScheme ? resolvingColorScheme(text, dark: dark) : text
        if hasLightDark { resolved = resolvingLightDark(resolved, dark: dark) }
        if hasStyle { resolved = inliningRootSVGStyles(resolved) }
        return resolved
    }

    /// Unwraps the `@media (prefers-color-scheme: …)` blocks that match the mode and drops the rest.
    nonisolated static func resolvingColorScheme(_ text: String, dark: Bool) -> String {
        var output = ""
        var rest = text[...]
        while let media = rest.range(of: "@media", options: .caseInsensitive),
              let open = rest[media.upperBound...].firstIndex(of: "{") {
            let condition = rest[media.upperBound..<open].lowercased()
            output += rest[..<media.lowerBound]
            guard condition.contains("prefers-color-scheme") else {
                output += rest[media.lowerBound...open]
                rest = rest[rest.index(after: open)...]
                continue
            }
            // The block's matching brace; an unbalanced block leaves the rest as it is.
            var depth = 0, close: Substring.Index?
            var index = open
            while index < rest.endIndex {
                if rest[index] == "{" { depth += 1 } else if rest[index] == "}" { depth -= 1; if depth == 0 { close = index; break } }
                index = rest.index(after: index)
            }
            guard let close else { output += rest[media.lowerBound...]; return output }
            if condition.contains("dark") == dark { output += rest[rest.index(after: open)..<close] }
            rest = rest[rest.index(after: close)...]
        }
        return output + rest
    }

    /// Replaces CSS `light-dark(lightValue, darkValue)` functions with the value for `dark`.
    nonisolated static func resolvingLightDark(_ text: String, dark: Bool) -> String {
        var output = ""
        var rest = text[...]
        while let call = rest.range(of: "light-dark(", options: .caseInsensitive) {
            output += rest[..<call.lowerBound]
            var depth = 1
            var comma: Substring.Index?
            var close: Substring.Index?
            var index = call.upperBound
            while index < rest.endIndex {
                let ch = rest[index]
                if ch == "(" { depth += 1 }
                else if ch == ")" {
                    depth -= 1
                    if depth == 0 { close = index; break }
                } else if ch == ",", depth == 1, comma == nil {
                    comma = index
                }
                index = rest.index(after: index)
            }
            guard let comma, let close else {
                output += rest[call.lowerBound...]
                return output
            }
            let lightVal = rest[call.upperBound..<comma].trimmingCharacters(in: .whitespacesAndNewlines)
            let darkVal = rest[rest.index(after: comma)..<close].trimmingCharacters(in: .whitespacesAndNewlines)
            output += dark ? darkVal : lightVal
            rest = rest[rest.index(after: close)...]
        }
        return output + rest
    }

    /// Promotes `<style>` rules targeting `:root` or `svg` into the `<svg>` opening tag's `style` attribute.
    nonisolated static func inliningRootSVGStyles(_ text: String) -> String {
        var declarations: [String] = []
        var scan = text[...]
        while let openTag = scan.range(of: "<style", options: .caseInsensitive),
              let tagEnd = scan[openTag.upperBound...].firstIndex(of: ">"),
              let closeTag = scan[scan.index(after: tagEnd)...].range(of: "</style>", options: .caseInsensitive) {
            let css = stripCSSComments(String(scan[scan.index(after: tagEnd)..<closeTag.lowerBound]))
            collectRootDeclarations(from: css, into: &declarations)
            scan = scan[closeTag.upperBound...]
        }
        guard !declarations.isEmpty else { return text }
        let merged = declarations.map { decl -> String in
            let trimmed = decl.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.hasSuffix(";") ? trimmed : trimmed + ";"
        }.joined(separator: " ").replacingOccurrences(of: "\"", with: "&quot;")

        guard let svgTag = findSVGOpeningTag(in: text) else { return text }
        let tagSlice = text[svgTag]
        if let styleAttr = findStyleAttributeValueStart(in: tagSlice) {
            var result = text
            result.insert(contentsOf: merged + " ", at: styleAttr)
            return result
        }
        let closeIdx = tagSlice.index(before: tagSlice.endIndex)
        let insertIdx = closeIdx > tagSlice.startIndex && text[text.index(before: closeIdx)] == "/"
            ? text.index(before: closeIdx) : closeIdx
        var result = text
        result.insert(contentsOf: " style=\"\(merged)\"", at: insertIdx)
        return result
    }

    nonisolated private static func stripCSSComments(_ css: String) -> String {
        var output = ""
        var rest = css[...]
        while let start = rest.range(of: "/*") {
            output += rest[..<start.lowerBound]
            guard let end = rest[start.upperBound...].range(of: "*/") else { return output }
            rest = rest[end.upperBound...]
        }
        return output + rest
    }

    nonisolated private static func collectRootDeclarations(from css: String, into declarations: inout [String]) {
        var ruleStart = css.startIndex
        var index = css.startIndex
        while index < css.endIndex {
            guard css[index] == "{" else { index = css.index(after: index); continue }
            let selector = css[ruleStart..<index].trimmingCharacters(in: .whitespacesAndNewlines)
            var depth = 0
            var close: String.Index?
            var cursor = index
            while cursor < css.endIndex {
                if css[cursor] == "{" { depth += 1 }
                else if css[cursor] == "}" {
                    depth -= 1
                    if depth == 0 { close = cursor; break }
                }
                cursor = css.index(after: cursor)
            }
            guard let close else { return }
            if !selector.hasPrefix("@") {
                let targetsRoot = selector.split(separator: ",").contains { part in
                    let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    return trimmed == ":root" || trimmed == "svg"
                }
                if targetsRoot {
                    let body = css[css.index(after: index)..<close].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !body.isEmpty { declarations.append(body) }
                }
            }
            index = css.index(after: close)
            ruleStart = index
        }
    }

    nonisolated private static func findSVGOpeningTag(in text: String) -> Range<String.Index>? {
        var index = text.startIndex
        while index < text.endIndex {
            guard text[index] == "<" else { index = text.index(after: index); continue }
            if text[index...].hasPrefix("<!--") {
                guard let end = text[index...].range(of: "-->") else { return nil }
                index = end.upperBound
                continue
            }
            if text[index...].hasPrefix("<?") {
                guard let end = text[index...].range(of: "?>") else { return nil }
                index = end.upperBound
                continue
            }
            let tail = text[index...]
            if tail.count >= 4, tail.prefix(4).lowercased() == "<svg" {
                let afterName = text.index(index, offsetBy: 4)
                if afterName < text.endIndex,
                   text[afterName].isWhitespace || text[afterName] == ">" || text[afterName] == "/" {
                    var quote: Character?
                    var cursor = afterName
                    while cursor < text.endIndex {
                        let ch = text[cursor]
                        if let q = quote {
                            if ch == q { quote = nil }
                        } else if ch == "\"" || ch == "'" {
                            quote = ch
                        } else if ch == ">" {
                            return index..<text.index(after: cursor)
                        }
                        cursor = text.index(after: cursor)
                    }
                    return nil
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    nonisolated private static func findStyleAttributeValueStart(in tag: Substring) -> String.Index? {
        var index = tag.startIndex
        while index < tag.endIndex {
            guard tag[index].isWhitespace else { index = tag.index(after: index); continue }
            var cursor = tag.index(after: index)
            while cursor < tag.endIndex, tag[cursor].isWhitespace { cursor = tag.index(after: cursor) }
            let rest = tag[cursor...]
            if rest.count >= 6, rest.prefix(5).lowercased() == "style" {
                var eq = tag.index(cursor, offsetBy: 5)
                while eq < tag.endIndex, tag[eq].isWhitespace { eq = tag.index(after: eq) }
                if eq < tag.endIndex, tag[eq] == "=" {
                    var q = tag.index(after: eq)
                    while q < tag.endIndex, tag[q].isWhitespace { q = tag.index(after: q) }
                    if q < tag.endIndex, tag[q] == "\"" || tag[q] == "'" {
                        return tag.index(after: q)
                    }
                }
            }
            index = cursor
        }
        return nil
    }
}
