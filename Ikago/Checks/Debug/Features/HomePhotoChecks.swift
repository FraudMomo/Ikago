#if DEBUG
import AppKit
import Foundation

/// Ikago Home's photo of the day, against the fixture server (`scripts/home_photo_fixture.py`): reading and filtering the
/// Commons answer, the addresses it may fetch, the wait after a refusal, one photo a day with the next one fetched
/// ahead, the cache's size, and nothing fetched while the setting is off. No check reaches Wikimedia.
@MainActor
enum HomePhotoChecks {
    private final class Clock {
        var date = Date(timeIntervalSince1970: 1_796_205_600)  // 2026-12-02 10:00 GMT
        func advance(days: Int = 0, seconds: TimeInterval = 0) { date = date.addingTimeInterval(Double(days) * 86_400 + seconds) }
    }

    private struct Stats: Decodable {
        var api = 0, limited = 0, lagged = 0, images = 0
        var userAgent: String?
        var query: String?
    }

    static func run(base: String) async {
        var failures = 0
        func check(_ value: Bool, _ title: String) {
            print("IKTEST homephoto \(value ? "PASS" : "FAIL") \(title)")
            if !value { failures += 1 }
        }
        guard let baseURL = URL(string: base), baseURL.host != nil else { print("IKTEST homephotochecks FAIL no fixture base"); return }
        let endpoints = HomePhotoEndpoints.fixture(base: baseURL)
        let session = URLSession(configuration: .ephemeral)
        func get(_ path: String) async -> Data? { try? await session.data(from: baseURL.appending(path: path)).0 }
        func stats() async -> Stats { (await get("stats")).flatMap { try? JSONDecoder().decode(Stats.self, from: $0) } ?? Stats() }
        func reset() async { _ = await get("reset") }
        let root = FileManager.default.temporaryDirectory.appending(path: "IkagoHomePhoto-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(identifier: "GMT")!

        // MARK: Addresses

        let live = HomePhotoEndpoints.live
        func allowsAPI(_ text: String) -> Bool { URL(string: text).map(live.allowsAPI) ?? false }
        func allowsImage(_ text: String) -> Bool { URL(string: text).map(live.allowsImage) ?? false }
        check(allowsAPI("https://commons.wikimedia.org/w/api.php?action=query"), "the Commons API address is allowed")
        check(!allowsAPI("http://commons.wikimedia.org/w/api.php") && !allowsAPI("https://commons.wikimedia.org.evil.example/w/api.php")
              && !allowsAPI("https://evil.example/commons.wikimedia.org") && !allowsAPI("https://user@commons.wikimedia.org/w/api.php")
              && !allowsAPI("https://commons.wikimedia.org:8443/w/api.php") && !allowsAPI("https://en.wikipedia.org/w/api.php"),
              "an insecure, look-alike, credentialed, other-port or other host is not the API")
        check(allowsImage("https://thumb.wikimedia.org/wikipedia/commons/thumb/a/ab/X.jpg/3840px-X.jpg?utm_source=commons.wikimedia.org") && allowsImage("https://upload.wikimedia.org/wikipedia/commons/a/ab/X.jpg")
              && allowsImage("https://upload.wikimedia.org:443/x.jpg"), "the Wikimedia thumbnail and original hosts are allowed")
        check(!allowsImage("http://upload.wikimedia.org/x.jpg") && !allowsImage("https://upload.wikimedia.org.evil.example/x.jpg") && !allowsImage("https://thumb.wikimedia.org.evil.example/x.jpg")
              && !allowsImage("https://wikimedia.org/x.jpg")
              && !allowsImage("https://commons.wikimedia.org/x.jpg") && !allowsImage("https://upload.wikimedia.org@evil.example/x.jpg")
              && !allowsImage("https://evil.example/upload.wikimedia.org/x.jpg") && !allowsImage("file:///etc/hosts"),
              "no other image address is fetched")

        // MARK: Request

        let long = HomePhotoSource.requestURL(live, width: 1920, startPrefix: "G", continuation: ["gcmcontinue": "file|AB CD+9", "continue": "gcmcontinue||"])?.absoluteString ?? ""
        check(long.hasPrefix("https://commons.wikimedia.org/w/api.php?action=query&format=json&formatversion=2&maxlag=5&generator=categorymembers"),
              "the request goes to the API with maxlag")
        check(long.contains("gcmtitle=Category%3AFeatured%20pictures%20of%20landscapes") && long.contains("iiprop=url%7Csize%7Cmime%7Cextmetadata")
              && long.contains("iiurlwidth=1920") && long.contains("gcmlimit=50") && long.contains("iiextmetadatafilter=Artist%7CLicenseShortName%7CLicenseUrl%7CObjectName%7CAttributionRequired"),
              "its parameters are percent-encoded")
        check(long.contains("gcmcontinue=file%7CAB%20CD%2B9") && long.contains("continue=gcmcontinue%7C%7C") && !long.contains("gcmstartsortkeyprefix"),
              "a continuation is sent back whole, with | and + encoded, and replaces the random start")
        check(HomePhotoSource.requestURL(live, width: 3840, startPrefix: "G")?.absoluteString.contains("gcmstartsortkeyprefix=G") == true, "a first request starts at a random place")
        check([(1440.0, 1920), (1920, 1920), (1921, 3840), (5120, 3840), (.nan, 1920), (-1, 1920), (.infinity, 1920)].allSatisfy { HomePhotoSource.thumbnailWidth(screenPixels: $0.0) == $0.1 },
              "the thumbnail width is a standard one that covers the screen")

        // MARK: Reading the answer

        let answer = await get("api") ?? Data()
        await reset()
        let parsed = HomePhotoSource.parse(answer, endpoints: endpoints)
        let batch = try? parsed.get()
        check(batch?.examined == 15, "all 15 files of the sample answer were looked at")
        check(batch?.candidates.map(\.title) == ["Sunrise over the Alps.jpg", "Misty valley in Autumn.jpg", "Lake at noon.png", "Small hills.jpg"],
              "only landscape JPEG and PNG photos of 1920 px or more, from the image host, with an artist, are kept: \(batch?.candidates.map(\.title) ?? [])")
        // A saved answer from the live API (trimmed to eight files): its thumbnails come from thumb.wikimedia.org.
        let sample = await get("real-sample.json") ?? Data()
        let real = try? HomePhotoSource.parse(sample, endpoints: .live).get()
        check(real?.examined == 8 && real?.candidates.map(\.artist) == ["Chmee2/Valtameri", "Eusebius", "Jardelsliumba", "Nikiforovvb"]
              && real?.candidates.filter({ $0.imageURL.hasPrefix("https://thumb.wikimedia.org/") }).count == 3
              && real?.candidates.allSatisfy({ ($0.imageURL.hasPrefix("https://thumb.wikimedia.org/") || $0.imageURL.hasPrefix("https://upload.wikimedia.org/")) && $0.license?.hasPrefix("CC BY") == true && $0.licenseURL != nil }) == true
              && real?.continuation?["continue"] == "gcmcontinue||",
              "a saved answer from the live API: wide panoramas and a credit table are left out, four photos with their artists remain (three thumbnails, one unscaled original)")
        let byTitle = Dictionary(uniqueKeysWithValues: (batch?.candidates ?? []).map { ($0.title, $0) })
        check(byTitle["Misty valley in Autumn.jpg"]?.artist == "René & Co (talk)", "the artist's HTML is plain text: \(byTitle["Misty valley in Autumn.jpg"]?.artist ?? "")")
        check(byTitle["Sunrise over the Alps.jpg"]?.artist == "Jane Doe" && byTitle["Sunrise over the Alps.jpg"]?.license == "CC BY-SA 3.0"
              && byTitle["Sunrise over the Alps.jpg"]?.licenseURL == "https://creativecommons.org/licenses/by-sa/3.0"
              && byTitle["Sunrise over the Alps.jpg"]?.pageURL == "https://commons.wikimedia.org/wiki/File:Sunrise_over_the_Alps.jpg", "the credit's parts are read")
        check(byTitle["Lake at noon.png"]?.licenseURL == nil && byTitle["Lake at noon.png"]?.license == "Public domain", "a licence without an address has only its name")
        check(byTitle["Small hills.jpg"]?.artist == "Anonymous <3 hills", "a decoded < stays text")
        check(batch?.continuation == ["gcmcontinue": "file|4d4953545920|99+7", "continue": "gcmcontinue||"], "the continuation is kept as given")

        func single(width: String, height: String = "2000", mime: String = "image/jpeg", size: String = "4000000", thumbWidth: String = "3840",
                    thumb: String = "http://127.0.0.1:1/home-photo/img/a.jpg", page: String = "https://commons.wikimedia.org/wiki/File:X.jpg") -> Data {
            Data("""
                {"query":{"pages":[{"title":"File:X.jpg","imageinfo":[{"width":\(width),"height":\(height),"size":\(size),"mime":"\(mime)","thumburl":"\(thumb)","thumbwidth":\(thumbWidth),
                "url":"https://upload.wikimedia.org/x.jpg","descriptionurl":"\(page)","extmetadata":{"Artist":{"value":"A"}}}]}]}}
                """.utf8)
        }
        let local = HomePhotoEndpoints.fixture(base: URL(string: "http://127.0.0.1:1/home-photo")!)
        func accepted(_ data: Data) -> Bool { ((try? HomePhotoSource.parse(data, endpoints: local).get())?.candidates.count ?? 0) == 1 }
        check(accepted(single(width: "3000")) && accepted(single(width: "3000.0")), "a whole number is accepted, written either way")
        check(![single(width: "\"3000\""), single(width: "true"), single(width: "3000.5"), single(width: "1e19"), single(width: "1e300"), single(width: "-3000"),
                single(width: "null"), single(width: "0"), single(width: "-0.0"), single(width: "3000", height: "0"), single(width: "3000", height: "-5"),
                single(width: "3000", height: "1e300"), single(width: "3000", height: "99999999999999999999"), single(width: "3000", thumbWidth: "-1"),
                single(width: "3000", thumbWidth: "1e300")].contains(where: accepted), "negative, fractional, boolean, text, zero and huge numbers are refused")
        check(!accepted(single(width: "3000", height: "1000")) && accepted(single(width: "3000", height: "1500")) && !accepted(single(width: "3000", height: "1200")),
              "the picture's ratio has to be between 1.3 and 2.4: 3.0 and 2.5 are out, 2.0 is in")
        check(!accepted(single(width: "1919", height: "1000")) && accepted(single(width: "1920", height: "1000")), "an original narrower than 1920 px is skipped")
        check(!accepted(single(width: "3000", mime: "image/gif")) && !accepted(single(width: "3000", mime: "image/svg+xml")) && !accepted(single(width: "3000", mime: "image/webp")),
              "only JPEG and PNG are kept")
        check(!accepted(single(width: "3000", thumb: "https://evil.example/a.jpg")) && !accepted(single(width: "3000", thumb: "https://upload.wikimedia.org/a.jpg"))
              && !accepted(single(width: "3000", thumb: "not a url")), "a thumbnail outside the allowed origin is refused")
        check(!accepted(single(width: "3000", page: "https://evil.example/wiki/File:X.jpg")) && !accepted(single(width: "3000", page: "http://commons.wikimedia.org/wiki/File:X.jpg")),
              "the file's page has to be on Commons over HTTPS")
        check(!accepted(single(width: "3000", size: "99999999999999999999")) && !accepted(single(width: "3000", size: "13000000")) && !accepted(single(width: "3000", size: "-1"))
              && accepted(single(width: "3000", size: "11000000")) && accepted(single(width: "5000", height: "3000", size: "13000000")),
              "a photo served unscaled is skipped past 12 MB, a huge or negative size too; a scaled one's original size doesn't matter")
        let lagged = HomePhotoSource.parse(Data(#"{"error":{"code":"maxlag","info":"Waiting"}}"#.utf8), endpoints: local)
        check(lagged == .failure(.lagged) && HomePhotoSource.parse(Data("<html>".utf8), endpoints: local) == .failure(.malformed)
              && (try? HomePhotoSource.parse(Data("{}".utf8), endpoints: local).get())?.candidates.isEmpty == true, "maxlag, junk and an empty answer are told apart")

        let html: [(String, String)] = [
            ("<a href=\"//commons.wikimedia.org/wiki/User:X\">Jane</a>", "Jane"),
            ("Jane &amp; Joe&nbsp;Smith", "Jane & Joe Smith"),
            ("&lt;b&gt;bold&lt;/b&gt;", "<b>bold</b>"),
            ("Ren&#233; &#x00E9;&#X41;", "René éA"),
            ("a&#99999999999;b &#xD800; &#0; &bogus; &", "a&#99999999999;b &#xD800; &bogus; &"),
            ("<!-- note --><span>Hi</span><script>x</script>", "Hix"),
            ("one<br/>two<p>three", "one two three"),
            ("  spaced \n\t out  ", "spaced out"),
            ("unterminated <a href=\"x", "unterminated"),
            ("2 < 3 and 5 > 4", "2 < 3 and 5 > 4"),
            ("evil\u{202E}name\u{200B}!", "evilname!"),
        ]
        for (input, expected) in html {
            let output = HomePhotoSource.plainText(fromHTML: input, limit: 80)
            check(output == expected, "HTML \(input.debugDescription) reads as \(output.debugDescription)")
        }
        let capped = HomePhotoSource.plainText(fromHTML: String(repeating: "<b>abc</b>", count: 100), limit: 20)
        check(capped.count == 20 && capped.hasSuffix("…"), "a long name is cut to the limit")

        // MARK: Waiting after a refusal

        check(HomePhotoBackoff.delay(failures: 1, retryAfter: nil) == 5 && HomePhotoBackoff.delay(failures: 2, retryAfter: nil) == 10
              && HomePhotoBackoff.delay(failures: 3, retryAfter: nil) == 20 && HomePhotoBackoff.delay(failures: 500, retryAfter: nil) == 3600,
              "the wait starts at 5 s, doubles, and stops at an hour")
        check(HomePhotoBackoff.delay(failures: 1, retryAfter: 7) == 7 && HomePhotoBackoff.delay(failures: 1, retryAfter: 1) == 5
              && HomePhotoBackoff.delay(failures: 1, retryAfter: 1e12) == 86_400 && HomePhotoBackoff.delay(failures: 1, retryAfter: .nan) == 5
              && HomePhotoBackoff.delay(failures: 1, retryAfter: -9) == 5, "Retry-After is honored when longer, and bounded")
        let reference = Date(timeIntervalSince1970: 1_445_412_480 - 10)
        check(HomePhotoBackoff.retryAfter("120") == 120 && HomePhotoBackoff.retryAfter("abc") == nil && HomePhotoBackoff.retryAfter("99999999999") == nil
              && HomePhotoBackoff.retryAfter(nil) == nil && HomePhotoBackoff.retryAfter("Wed, 21 Oct 2015 07:28:00 GMT", now: reference) == 10,
              "Retry-After is read as seconds or as a date")

        // MARK: A day at a time

        await reset()
        let clock = Clock()
        let folder = root.appending(path: "good")
        var changes = 0
        let store = HomePhotoStore(directory: folder, endpoints: endpoints, width: 1920, now: { clock.date }, calendar: gregorian, startPrefix: { "G" })
        store.onChange = { changes += 1 }
        await store.refresh()
        var seen = await stats()
        func files(_ directory: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted() }
        check(seen.api == 1 && seen.images == 2, "the first day costs one API request and two downloads (today's and tomorrow's): api=\(seen.api) images=\(seen.images)")
        check(seen.userAgent?.hasPrefix("Ikago/") == true && seen.userAgent?.hasSuffix("(https://github.com/FraudMomo/Ikago)") == true, "the User-Agent names the app and where to reach it: \(seen.userAgent ?? "")")
        check(seen.query?.contains("gcmstartsortkeyprefix=G") == true && seen.query?.contains("iiurlwidth=1920") == true && seen.query?.contains("maxlag=5") == true,
              "the first request starts at a random place and asks for the screen's width")
        check(store.state.current?.day == 20261202 && store.state.next != nil && store.state.next?.day == nil && store.state.pending.count == 2 && changes == 1,
              "today's photo is in place, tomorrow's is ready, two are left")
        check(files(folder).count == 3 && [store.state.current, store.state.next].compactMap({ $0.flatMap(store.fileURL) }).allSatisfy { HomePhotoImage.dimensions(of: $0) != nil },
              "only state and the two photos are on disk, and both are pictures")
        let firstCurrent = store.state.current?.file, firstNext = store.state.next?.file
        await store.refresh()
        seen = await stats()
        check(seen.api == 1 && seen.images == 2, "refreshing again the same day asks for nothing")

        clock.advance(days: 1)
        await store.refresh()
        seen = await stats()
        check(store.state.current?.file == firstNext && store.state.current?.day == 20261203 && changes == 2, "the next day shows the photo fetched ahead")
        check(seen.api == 1 && seen.images == 3 && store.state.next != nil && store.state.pending.count == 1, "and fetches another ahead: api=\(seen.api) images=\(seen.images)")
        check(files(folder).count == 3 && !FileManager.default.fileExists(atPath: folder.appending(path: firstCurrent ?? "none").path), "yesterday's file is deleted, at most two photos are kept")
        clock.advance(days: 1)
        await store.refresh()
        clock.advance(days: 1)
        await store.refresh()
        seen = await stats()
        check(seen.api == 2 && seen.query?.contains("gcmcontinue=file%7C4d4953545920%7C99%2B7") == true && seen.query?.contains("continue=gcmcontinue%7C%7C") == true
              && seen.query?.contains("gcmstartsortkeyprefix") == false, "only when the list ran out was the next batch asked for, with its continuation")
        check(store.state.continuation == nil && store.state.started && store.state.current?.day == 20261205 && store.state.next != nil,
              "the end of the category is noticed (the next batch starts over)")
        let seenTitles = [store.state.current, store.state.next].compactMap { $0?.candidate.title } + store.state.pending.map(\.title)
        check(Set(seenTitles).count == seenTitles.count, "no photo is queued twice")

        // A stray file goes; a new run of the app picks up where it was.
        try? Data("junk".utf8).write(to: folder.appending(path: "old-photo.jpg"))
        let reopened = HomePhotoStore(directory: folder, endpoints: endpoints, width: 1920, now: { clock.date }, calendar: gregorian)
        check(files(folder).count == 3 && !files(folder).contains("old-photo.jpg") && reopened.state == store.state, "the cache is trimmed to today's and tomorrow's photo, and survives a restart")

        // The last good photo stays when nothing new can be fetched: the list is used up and the API refuses.
        clock.advance(days: 1)
        await store.refresh()
        let keptFile = store.state.current?.file
        if let next = store.state.next { try? FileManager.default.removeItem(at: folder.appending(path: next.file)) }
        await reset()
        clock.advance(days: 1)
        let limited = HomePhotoEndpoints(api: baseURL.appending(path: "limited"), imageOrigins: endpoints.imageOrigins, scheme: "http")
        let offline = HomePhotoStore(directory: folder, endpoints: limited, width: 1920, now: { clock.date }, calendar: gregorian)
        let exhausted = offline.state.pending.isEmpty
        await offline.refresh()
        seen = await stats()
        check(exhausted && seen.limited == 1 && offline.state.current?.file == keptFile && offline.state.current.flatMap(offline.fileURL) != nil,
              "when the API refuses, the last good photo stays (limited=\(seen.limited))")

        // MARK: Refusals

        await reset()
        let throttled = HomePhotoStore(directory: root.appending(path: "limited"), endpoints: limited, width: 1920, now: { clock.date }, calendar: gregorian)
        let start = clock.date
        await throttled.refresh()
        seen = await stats()
        check(seen.limited == 1 && seen.api == 0 && throttled.state.current == nil && throttled.state.backoff.failures == 1
              && throttled.state.backoff.notBefore == start.addingTimeInterval(7), "429 with Retry-After: 7 waits 7 s and shows nothing new")
        await throttled.refresh()
        seen = await stats()
        check(seen.limited == 1, "no request while the wait lasts")
        clock.advance(seconds: 8)
        await throttled.refresh()
        seen = await stats()
        check(seen.limited == 2 && throttled.state.backoff.failures == 2 && throttled.state.backoff.notBefore == clock.date.addingTimeInterval(10),
              "after the wait the next refusal waits twice as long")
        clock.advance(seconds: 11)
        await throttled.refresh()
        check(throttled.state.backoff.failures == 3 && throttled.state.backoff.notBefore == clock.date.addingTimeInterval(20), "and twice again")
        let laggedStore = HomePhotoStore(directory: root.appending(path: "lagged"), endpoints: HomePhotoEndpoints(api: baseURL.appending(path: "lagged"), imageOrigins: endpoints.imageOrigins, scheme: "http"),
                                         width: 1920, now: { clock.date }, calendar: gregorian)
        await laggedStore.refresh()
        check(laggedStore.state.backoff.failures == 1 && laggedStore.state.backoff.notBefore == clock.date.addingTimeInterval(5), "a maxlag answer backs off too")
        check(HomePhotoStore(directory: root.appending(path: "limited"), endpoints: limited, width: 1920, now: { clock.date }, calendar: gregorian).state.backoff == throttled.state.backoff,
              "the wait survives a restart")

        // MARK: Downloads and decoding

        let network = HomePhotoNetwork(endpoints: endpoints)
        let photoURL = baseURL.appending(path: "img/a.jpg")
        var big: (file: URL, response: HTTPURLResponse)?
        do { big = try await network.download(photoURL, maxBytes: 1_000_000, accept: "image/jpeg") } catch { big = nil }
        defer { if let big { try? FileManager.default.removeItem(at: big.file) } }
        check(big != nil && big?.response.value(forHTTPHeaderField: "Content-Type") == "image/jpeg", "a photo downloads")
        var cappedOut = false
        do { let file = try await network.download(photoURL, maxBytes: 1000, accept: "image/jpeg").file; try? FileManager.default.removeItem(at: file) } catch HomePhotoNetworkError.tooLarge { cappedOut = true } catch {}
        check(cappedOut, "a download past its size limit is cut off")
        var gone = false
        do { let file = try await network.download(baseURL.appending(path: "img/missing.jpg"), maxBytes: 1_000_000, accept: "image/jpeg").file; try? FileManager.default.removeItem(at: file) } catch HomePhotoNetworkError.unusable { gone = true } catch {}
        check(gone, "a missing photo is told apart from a refusal")
        var fake: URL?
        do { fake = try await network.download(baseURL.appending(path: "img/fake.jpg"), maxBytes: 1_000_000, accept: "image/jpeg").file } catch {}
        defer { if let fake { try? FileManager.default.removeItem(at: fake) } }
        check(fake != nil && HomePhotoImage.dimensions(of: fake!) == nil, "a file that isn't a picture is not accepted, whatever it is called")
        if let file = big?.file {
            let small = await Task.detached { HomePhotoImage.downsample(file, maxPixel: 800) }.value
            check(HomePhotoImage.dimensions(of: file)?.width == 1920 && small?.width == 800 && small?.height == 450, "a photo is scaled down while decoding, off the main thread")
        }

        // MARK: The setting

        await reset()
        let modelFolder = root.appending(path: "model")
        let model = HomePhoto(store: HomePhotoStore(directory: modelFolder, endpoints: endpoints, width: 1920, calendar: gregorian))
        let state = BrowserState(store: SessionStore(directory: root.appending(path: "session")))
        model.update(enabled: false, mayFetch: true)
        try? await Task.sleep(for: .milliseconds(400))
        seen = await stats()
        check(seen.api == 0 && seen.images == 0 && model.image == nil && !FileManager.default.fileExists(atPath: modelFolder.path), "with the setting off nothing is fetched or kept")
        check(state.browserPreferences.homePhoto == nil, "the setting is unset until the person turns it on")
        model.setEnabled(true, in: state)
        for _ in 0..<100 where model.image == nil { try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .milliseconds(500))
        seen = await stats()
        check(state.browserPreferences.homePhoto == true && model.image != nil && model.credit?.artist.isEmpty == false && model.credit?.pageURL.host == "commons.wikimedia.org",
              "turning it on fetches right away and shows the photo with its credit")
        check(seen.api == 1 && seen.images == 2, "one API request and two downloads: api=\(seen.api) images=\(seen.images)")
        check(max(model.image?.size.width ?? 0, model.image?.size.height ?? 0) <= 3840, "the decoded picture is no bigger than the largest screen needs")
        let shown = model.image
        model.update(enabled: true, mayFetch: false)
        model.update(enabled: true, mayFetch: true)
        try? await Task.sleep(for: .milliseconds(400))
        seen = await stats()
        check(model.image === shown && seen.api == 1 && seen.images == 2, "another Home page shares the same decoded picture and asks for nothing")
        model.setEnabled(false, in: state)
        try? await Task.sleep(for: .milliseconds(600))
        check(model.image == nil && model.credit == nil && state.browserPreferences.homePhoto == nil && !FileManager.default.fileExists(atPath: modelFolder.path),
              "turning it off clears the picture and deletes what was fetched")
        model.update(enabled: false, mayFetch: true)
        model.update(enabled: true, mayFetch: false)
        try? await Task.sleep(for: .milliseconds(400))
        let after = await stats()
        check(after.api == 1 && after.images == 2 && model.image == nil, "a private window never fetches, and off stays off")

        print("IKTEST homephotochecks \(failures == 0 ? "PASS" : "FAIL") failures=\(failures)")
    }
}
#endif
