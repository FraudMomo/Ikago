import AppKit
import ImageIO
import Observation
import UniformTypeIdentifiers

/// Reading the photo files without ever decoding a full-size photo on the main thread.
enum HomePhotoImage {
    /// The pixel size from the file's header, only for a JPEG or PNG of a sane size; nil for anything else.
    static func dimensions(of file: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0, let type = CGImageSourceGetType(source) as String?,
              type == UTType.jpeg.identifier || type == UTType.png.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = HomePhotoSource.integer(properties[kCGImagePropertyPixelWidth], in: 1...16_384),
              let height = HomePhotoSource.integer(properties[kCGImagePropertyPixelHeight], in: 1...16_384) else { return nil }
        return (width, height)
    }

    /// The photo scaled down to `maxPixel` on its long side, decoded now, in the orientation it should show.
    static func downsample(_ file: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(256, min(maxPixel, 8192)),
        ] as CFDictionary)
    }
}

/// Ikago Home's photo of the day, one for the whole app: every Home tab in every window draws this one decoded image,
/// scaled to the biggest screen. Off unless the person turned it on (`BrowserPreferences.homePhoto`); until then nothing
/// is fetched and nothing is kept.
@MainActor @Observable
final class HomePhoto {
    static let shared = HomePhoto()

    /// What the credit line says and links to.
    struct Credit: Equatable {
        let artist: String
        let license: String?
        let licenseURL: URL?
        let pageURL: URL
    }

    private(set) var image: NSImage?
    private(set) var credit: Credit?
    /// Bumped when the picture changes, for the fade.
    private(set) var version = 0

    @ObservationIgnored private let store: HomePhotoStore
    @ObservationIgnored private var enabled = false
    @ObservationIgnored private var shownFile: String?
    @ObservationIgnored private var decoding: Task<Void, Never>?
    /// Home pages on screen that may fetch.
    @ObservationIgnored private var viewers = 0

    init(store: HomePhotoStore = HomePhotoStore(directory: SessionStore.standard.directory.appending(path: "HomePhoto", directoryHint: .isDirectory),
                                                endpoints: .current,
                                                width: HomePhotoSource.thumbnailWidth(screenPixels: HomePhoto.largestScreenPixels))) {
        self.store = store
        store.onChange = { [weak self] in self?.showCurrent() }
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dayChanged() }
        }
    }

    /// A Home page appeared or its setting changed. A private window only shows what is already here: it never fetches.
    func update(enabled: Bool, mayFetch: Bool) {
        guard enabled else { return }
        self.enabled = true
        showCurrent()
        if mayFetch { refresh() }
    }

    func attach() { viewers += 1 }
    func detach() { viewers = max(0, viewers - 1) }

    /// The switch in Settings and on Home. Turning it on fetches at once; turning it off deletes what was fetched.
    func setEnabled(_ on: Bool, in state: BrowserState) {
        state.browserPreferences.homePhoto = on ? true : nil
        enabled = on
        if on {
            showCurrent()
            refresh()
        } else {
            decoding?.cancel()
            shownFile = nil
            image = nil
            credit = nil
            version += 1
            store.removeEverything()
        }
    }

    private func refresh() {
        guard enabled else { return }
        Task { await store.refresh() }
    }

    private func dayChanged() {
        if enabled, viewers > 0 { refresh() }
    }

    /// Decodes today's photo, off the main thread, and shows it. A file that can't be read is dropped.
    private func showCurrent() {
        guard enabled, let slot = store.state.current, slot.file != shownFile, let file = store.fileURL(slot) else { return }
        shownFile = slot.file
        let pixels = Self.targetPixels
        decoding?.cancel()
        decoding = Task {
            let decoded = await Task.detached(priority: .userInitiated) { HomePhotoImage.downsample(file, maxPixel: pixels) }.value
            guard !Task.isCancelled, shownFile == slot.file else { return }
            guard let decoded, let page = URL(string: slot.candidate.pageURL) else {
                shownFile = nil
                store.discardCurrent()
                return
            }
            image = NSImage(cgImage: decoded, size: NSSize(width: decoded.width, height: decoded.height))
            credit = Credit(artist: slot.candidate.artist, license: slot.candidate.license,
                            licenseURL: slot.candidate.licenseURL.flatMap(URL.init(string:)), pageURL: page)
            version += 1
        }
    }

    // MARK: Screens

    /// The longest side, in pixels, of the biggest screen.
    static var largestScreenPixels: Double {
        NSScreen.screens.map { max($0.frame.width, $0.frame.height) * $0.backingScaleFactor }.max() ?? 2560
    }

    /// What the photo is scaled to: a window is never bigger than the biggest screen, and a 3840 px thumbnail never more.
    private static var targetPixels: Int { Int(min(max(largestScreenPixels, 1280), 3840)) }
}
