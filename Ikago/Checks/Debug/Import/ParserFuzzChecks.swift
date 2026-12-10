#if DEBUG
import Compression
import CryptoKit
import Foundation
import PDFKit

/// Every parser of data Ikago didn't write: other browsers' files, export archives, extension packages. A damaged
/// or hostile file must throw or yield less, never trap and end Ikago. Each parser gets valid seeds that a seeded
/// fuzz then corrupts. Passing means the process is still alive at the end (a trap ends it without the PASS line).
@MainActor
enum ParserFuzzChecks {
    static func run(iterations: Int = 3000) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "IkagoParserFuzz-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        // Files go through ImportFileParser.read, which picks the parser by name and first bytes, as Import does.
        let bookmarks = Data("""
            <!DOCTYPE NETSCAPE-Bookmark-file-1><DL><p><DT><H3>Bar</H3><DL><p><DT><A HREF="https://a.test/" ADD_DATE="1">A &amp; B</A>
            <DT><A HREF="https://b.test/">B</A></DL><p></DL>
            """.utf8)
        let history = Data((#"{"history":[{"url":"https://a.test/","title":"A","time_usec":1700000000000000,"visit_count":3}],"#
                            + #""tabs":[{"url":"https://b.test/","title":"B"}],"#
                            + #""cookies":[{"domain":"a.test","name":"n","value":"v","path":"/","expirationDate":1e10}]}"#).utf8)
        let passwords = Data("name,url,username,password,note\nsite,https://site.test/login,bo,secret,\n".utf8)
        let cookies = Data("a.test\tTRUE\t/\tFALSE\t2000000000\tname\tvalue\n".utf8)
        let zip = ZipArchive.write([.init(name: "Bookmarks.html", data: bookmarks), .init(name: "History.json", data: history),
                                    .init(name: "Passwords.csv", data: passwords)])
        let files: [(String, Data)] = [
            ("Session.snss", BrowserImportChecks.sessionFixture()), ("Grouped.snss", ChromiumGroupFixture.grouped()),
            ("Export.zip", zip), ("Bookmarks.html", bookmarks), ("History.json", history), ("Passwords.csv", passwords),
            ("Cookies.txt", cookies), ("Session.jsonlz4", firefox(history)),
        ]
        let cookieFile = safariCookies()
        let crx = crxPackage()
        let csvText = String(decoding: passwords, as: UTF8.self)

        // Exact values random corruption rarely makes: numbers past every integer type, in a file JSON allows.
        let huge = Data(#"{"history":[{"url":"https://a.test/","title":"A","time":1e300,"time_usec":-1e300,"visit_count":1e300,"typed_count":1e19}],"cookies":[{"domain":"a.test","name":"n","value":"v","expirationDate":1e300}]}"#.utf8)
        let hugeURL = folder.appending(path: "Huge.json")
        try? huge.write(to: hugeURL)
        _ = try? ImportFileParser.read(hugeURL)
        print("IKTEST parserfuzz PASS numbers past every integer type don't end Ikago")

        // The Commons answer Ikago Home's photo comes from, and the HTML its credit is read from.
        let photoEndpoints = HomePhotoEndpoints.fixture(base: URL(string: "http://127.0.0.1:1/home-photo")!)
        let photoAnswer = Data(#"{"continue":{"gcmcontinue":"file|AB|1","continue":"gcmcontinue||"},"query":{"pages":[{"title":"File:A.jpg","imageinfo":[{"width":5472,"height":3648,"size":4123456,"mime":"image/jpeg","thumburl":"http://127.0.0.1:1/home-photo/img/a.jpg","thumbwidth":3840,"url":"http://127.0.0.1:1/home-photo/img/a.jpg","descriptionurl":"https://commons.wikimedia.org/wiki/File:A.jpg","extmetadata":{"Artist":{"value":"<a href=\"//commons.wikimedia.org/wiki/User:X\">Ren&#233; &amp; Co</a>"},"LicenseShortName":{"value":"CC BY-SA 3.0"},"LicenseUrl":{"value":"https://creativecommons.org/licenses/by-sa/3.0"}}}]}]}}"#.utf8)
        let photoHTML = Data("<!-- c --><a href=\"//x\" title=\"t\">Ren&#233; &amp; &#x41;<br/>Co</a> &lt;3 &bogus; &#99999999999;".utf8)
        let photoHuge = Data(#"{"continue":{"a":"b"},"query":{"pages":[{"title":"File:A.jpg","imageinfo":[{"width":1e300,"height":-1e300,"size":1e19,"thumbwidth":99999999999999999999,"mime":"image/jpeg"}]}]}}"#.utf8)
        _ = HomePhotoSource.parse(photoHuge, endpoints: photoEndpoints)
        _ = HomePhotoBackoff.retryAfter("1e999")
        _ = HomePhotoBackoff.retryAfter("99999999999999999999999")
        print("IKTEST parserfuzz PASS photo answer numbers past every integer type don't end Ikago")

        // The notes file: sealed notes with stuck places, and its numbers past what a page area can hold.
        let notesFile = Data(#"{"notes":[{"color":"pink","created":1700000000,"id":"a","modified":1700000001,"space":"S","sticky":{"collapsed":false,"wholeSite":true,"x":0.5,"y":0.25},"text":"Note #tag https://a.test","title":"A","url":"https://a.test/x"}],"version":2}"#.utf8)
        let notesHuge = Data(#"{"notes":[{"created":1e300,"id":"a","modified":-1e300,"sticky":{"x":1e300,"y":-1e300},"text":"x"}],"version":2}"#.utf8)
        _ = try? NoteFile.decode(notesHuge)
        print("IKTEST parserfuzz PASS notes file numbers past what a page holds don't end Ikago")

        // The live folders' readers: a feed, an Atom feed, GitHub's answer, a page naming a feed, and dates, past every limit.
        let feed = Data(#"<?xml version="1.0"?><rss version="2.0"><channel><title>T</title><item><title>A &amp; B</title><link>/a</link><guid>g</guid><pubDate>Wed, 01 May 2024 12:30:00 +0200</pubDate></item><item><title><![CDATA[C]]></title><link>https://a.test/c</link></item></channel></rss>"#.utf8)
        let atom = Data(#"<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>E</title><id>i</id><link rel="alternate" href="/e"/><updated>2024-05-01T10:30:00.5+02:00</updated></entry></feed>"#.utf8)
        let search = Data(#"{"items":[{"number":12,"title":"Fix","html_url":"https://github.com/o/r/pull/12","repository_url":"https://api.github.com/repos/o/r","updated_at":"2024-05-01T10:30:00Z"}]}"#.utf8)
        let hugeSearch = Data(#"{"items":[{"number":1e300,"title":"T","html_url":"https://a.test/","repository_url":"https://a.test/x/y","updated_at":"99999999999999999999-99-99T99:99:99+99999999999"}]}"#.utf8)
        let linkPage = Data(#"<html><head><link rel="alternate" type="application/rss+xml" href="/feed.xml"><link href='/a.xml' type='application/atom+xml' rel=alternate></head></html>"#.utf8)
        let feedBase = URL(string: "https://site.test/feed")!
        _ = GitHubSearch.parse(hugeSearch)
        for date in ["99999999999999999999-01-01", "2024-05-01T10:30:00+99999999999999999999", "Wed, 99999999999 May 2024 12:30:00", "1e300", "T", ""] {
            _ = LiveFeedDate.parse(date)
        }
        print("IKTEST parserfuzz PASS live folder numbers and dates past every integer type don't end Ikago")

        // History's journal: its record framing, and the records inside (sealed by Ikago, still never trusted).
        let historyRecord = Data(#"[{"url":"https://a.test/","title":"A","time":1700000000000,"visits":3,"typed":1}]"#.utf8)
        let historyJournal = HistoryStore.frame((try? SealedStorage.seal(historyRecord)) ?? Data())
        let historyHuge = Data(#"[{"url":"https://a.test/","title":"A","time":1e300,"visits":9223372036854775807,"typed":-9223372036854775808}]"#.utf8)
        _ = HistoryStore.records(HistoryStore.frame((try? SealedStorage.seal(historyHuge)) ?? Data()))
        let clamped = HistoryStore.usable([Visit(url: "https://a.test/", title: "A", time: 1, visits: .max, typed: .min)]).first
        print("IKTEST parserfuzz \(clamped?.visits == 1_000_000 && clamped?.typed == 0 ? "PASS" : "FAIL") history counts past every limit are clamped")

        // Firefox's saved addresses (autofill-profiles.json).
        let firefoxAutofill = Data(#"{"version":1,"addresses":[{"given-name":"A","family-name":"B","street-address":"1 Road\nFlat 2","address-level2":"Town","country":"GB"}],"creditCards":[{}]}"#.utf8)

        let nativeHost = Data(#"{"name":"com.example.host","path":"/bin/cat","type":"stdio","allowed_origins":["chrome-extension://abcdefghijklmnopabcdefghijklmnop/"]}"#.utf8)

        // The Print card's page range as typed, and the PDF the engine hands it (page counts and pages of damaged bytes).
        let rangeText = Data("1-3, 5; 7–9".utf8)
        let printDocument = PDFDocument()
        printDocument.insert(PDFPage(), at: 0)
        let printPDF = printDocument.dataRepresentation() ?? Data()
        for text in ["", "  ", "0", "99999999999999999999", "3-1", "1-99999999999999999999", "-", "1--2", ",", "٣", "1e5", "९"] {
            _ = PrintPageRange.parse(text).pages(count: 7)
        }
        print("IKTEST parserfuzz PASS page ranges past every integer type don't end Ikago")

        var alive = 0
        var rng = SeededRandom(seed: 0x1CA61)
        for index in 0..<iterations {
            let (name, seed) = files[index % files.count]
            let url = folder.appending(path: "\(index % 4)-\(name)")
            try? mutate(seed, &rng).write(to: url)
            _ = try? ImportFileParser.read(url, chromiumGroupNamespace: "fuzz")
            _ = try? ImportFileParser.safariCookies(mutate(cookieFile, &rng))
            _ = try? CRXVerifier.verifiedArchive(mutate(crx.data, &rng), id: crx.id, requirePublisher: false)
            _ = try? ZipArchive.read(mutate(zip, &rng))
            _ = try? PasswordImport.parse(String(decoding: mutate(Data(csvText.utf8), &rng), as: UTF8.self))
            _ = HomePhotoSource.parse(mutate(photoAnswer, &rng), endpoints: photoEndpoints)
            _ = try? NoteFile.decode(mutate(notesFile, &rng))
            _ = HistoryStore.records(mutate(historyJournal, &rng))
            _ = try? AutofillImport.firefox(mutate(firefoxAutofill, &rng))
            _ = ChromiumNativeHosts.host(mutate(nativeHost, &rng))
            if index % 10 == 0 { _ = HistoryStore.records(HistoryStore.frame((try? SealedStorage.seal(mutate(historyRecord, &rng))) ?? Data())) }
            _ = PrintPageRange.parse(String(decoding: mutate(rangeText, &rng), as: UTF8.self)).pages(count: index % 12)
            let damagedPDF = mutate(printPDF, &rng)
            _ = PrintPDF.pageCount(of: damagedPDF)
            _ = PrintPDF.finish(damagedPDF, pages: [1, 2, 0, -1, .max], decoration: .init(title: "T", address: "A", date: "D"))
            _ = LiveFeedParser.parse(mutate(feed, &rng), base: feedBase)
            _ = LiveFeedParser.parse(mutate(atom, &rng), base: feedBase)
            _ = GitHubSearch.parse(mutate(search, &rng))
            _ = LiveFeedDiscovery.feedURL(inHTML: mutate(linkPage, &rng), page: feedBase)
            _ = LiveFeedDate.parse(String(decoding: mutate(Data("Wed, 01 May 2024 12:30:00 +0200".utf8), &rng), as: UTF8.self))
            _ = LiveFeedDate.parse(String(decoding: mutate(Data("2024-05-01T10:30:00.250+02:00".utf8), &rng), as: UTF8.self))
            _ = HomePhotoSource.plainText(fromHTML: String(decoding: mutate(photoHTML, &rng), as: UTF8.self), limit: 40)
            _ = HomePhotoBackoff.retryAfter(String(decoding: mutate(Data("Wed, 21 Oct 2015 07:28:00 GMT".utf8), &rng), as: UTF8.self))
            alive += 1
        }
        print("IKTEST parserfuzz PASS \(alive) rounds of corrupted session, archive, bookmark, history, cookie, password, extension, photo-answer, notes, history journal, autofill, live folder feed, page range and print PDF files")
        // The seeds themselves must still parse, or the fuzz would only be testing the first check.
        let seedsParse = files.allSatisfy { name, data in
            let url = folder.appending(path: "seed-\(name)")
            try? data.write(to: url)
            return (try? ImportFileParser.read(url, chromiumGroupNamespace: "fuzz")) != nil
        } && ((try? ImportFileParser.safariCookies(cookieFile))?.isEmpty == false)
          && (try? CRXVerifier.verifiedArchive(crx.data, id: crx.id, requirePublisher: false)) != nil
          && (try? NoteFile.decode(notesFile))?.first?.sticky?.y == 0.25
          && HistoryStore.records(historyJournal).first?.first?.visits == 3
          && (try? AutofillImport.firefox(firefoxAutofill))?.addresses.first?.line2 == "Flat 2"
          && ChromiumNativeHosts.host(nativeHost) == "com.example.host"
          && (try? HomePhotoSource.parse(photoAnswer, endpoints: photoEndpoints).get())?.candidates.count == 1
          && LiveFeedParser.parse(feed, base: feedBase)?.count == 2 && LiveFeedParser.parse(atom, base: feedBase)?.count == 1
          && GitHubSearch.parse(search)?.count == 1 && LiveFeedDiscovery.feedURL(inHTML: linkPage, page: feedBase) != nil
          && PrintPageRange.parse("1-3, 5; 7–9").pages(count: 8) == [1, 2, 3, 5, 7, 8]
          && PrintPDF.pageCount(of: printPDF) == 1 && PrintPDF.finish(printPDF, pages: [1], decoration: nil) != nil
          && LiveFeedDate.parse("Wed, 01 May 2024 12:30:00 +0200") != nil && LiveFeedDate.parse("2024-05-01T10:30:00.250+02:00") != nil
          && HomePhotoSource.plainText(fromHTML: String(decoding: photoHTML, as: UTF8.self), limit: 40) == "René & A Co <3 &bogus; &#99999999999;"
        print("IKTEST parserfuzz \(seedsParse ? "PASS" : "FAIL") every valid seed parses")
        print("IKTEST parserfuzzchecks \(seedsParse ? "PASS" : "FAIL")")
    }

    /// xorshift64*, so a failing corruption replays exactly.
    struct SeededRandom {
        var state: UInt64
        init(seed: UInt64) { state = seed == 0 ? 1 : seed }
        mutating func next() -> UInt64 {
            state ^= state >> 12; state ^= state << 25; state ^= state >> 27
            return state &* 0x2545_F491_4F6C_DD1D
        }
    }

    /// Flipped bytes, truncation, and huge values.
    static func mutate(_ data: Data, _ rng: inout SeededRandom) -> Data {
        var bytes = [UInt8](data)
        guard bytes.count > 8 else { return data }
        switch rng.next() % 4 {
        case 0: for _ in 0..<(1 + rng.next() % 8) { bytes[Int(rng.next() % UInt64(bytes.count))] = UInt8(truncatingIfNeeded: rng.next()) }
        case 1: bytes = Array(bytes.prefix(Int(rng.next() % UInt64(bytes.count))))
        case 2:
            let at = Int(rng.next() % UInt64(bytes.count - 4))
            for offset in 0..<4 { bytes[at + offset] = offset == 3 ? UInt8(truncatingIfNeeded: rng.next()) : 0xFF }
        default:
            let at = Int(rng.next() % UInt64(bytes.count - 8))
            bytes.replaceSubrange(at..<at + 8, with: withUnsafeBytes(of: rng.next().bigEndian) { Array($0) })
        }
        return Data(bytes)
    }

    /// Firefox's mozLz40: magic, little-endian size, raw LZ4.
    static func firefox(_ json: Data) -> Data {
        var out = [UInt8](repeating: 0, count: json.count + 64)
        let written = json.withUnsafeBytes { source in
            compression_encode_buffer(&out, out.count, source.bindMemory(to: UInt8.self).baseAddress!, json.count, nil, COMPRESSION_LZ4_RAW)
        }
        let size = UInt32(json.count)
        return Data("mozLz40\0".utf8) + Data([UInt8(size & 0xFF), UInt8(size >> 8 & 0xFF), UInt8(size >> 16 & 0xFF), UInt8(size >> 24)])
            + Data(out.prefix(written))
    }

    /// Safari's Cookies.binarycookies with one page and one cookie, laid out as `ImportFileParser.safariCookies` reads it.
    static func safariCookies() -> Data {
        func le32(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 24 & 0xFF)] }
        func be32(_ v: Int) -> [UInt8] { le32(v).reversed() }
        let strings = Array("a.test\0name\0/\0value\0".utf8)
        var cookie = le32(56 + strings.count) + le32(0) + le32(5) + le32(0)
        cookie += le32(56) + le32(56 + 7) + le32(56 + 12) + le32(56 + 14) + le32(0) + le32(0)
        withUnsafeBytes(of: (2_000_000_000.0 as Double).bitPattern.littleEndian) { cookie += $0 }
        withUnsafeBytes(of: (1_000_000_000.0 as Double).bitPattern.littleEndian) { cookie += $0 }
        cookie += strings
        let page = [0x00, 0x00, 0x01, 0x00] + le32(1) + le32(16) + le32(0) + cookie
        return Data(Array("cook".utf8) + be32(1) + be32(page.count) + page)
    }

    /// A store package signed by a fresh developer key, as `CRXVerifierChecks` builds them.
    static func crxPackage() -> (data: Data, id: String) {
        let developer = P256.Signing.PrivateKey()
        let key = [UInt8](developer.publicKey.derRepresentation)
        let crxID = Array(SHA256.hash(data: key).prefix(16))
        func varint(_ value: Int) -> [UInt8] {
            var value = value, out: [UInt8] = []
            repeat { var byte = UInt8(value & 0x7F); value >>= 7; if value > 0 { byte |= 0x80 }; out.append(byte) } while value > 0
            return out
        }
        func field(_ number: Int, _ value: [UInt8]) -> [UInt8] { varint(number << 3 | 2) + varint(value.count) + value }
        let archive = ZipArchive.write([.init(name: "manifest.json", data: Data(#"{"manifest_version":3,"name":"x","version":"1"}"#.utf8))])
        let signedHeader = field(1, crxID)
        var message = Data("CRX3 SignedData".utf8) + [0]
        withUnsafeBytes(of: UInt32(signedHeader.count).littleEndian) { message.append(contentsOf: $0) }
        message.append(contentsOf: signedHeader); message.append(archive)
        let signature = [UInt8]((try? developer.signature(for: message).derRepresentation) ?? Data())
        let header = field(3, field(1, key) + field(2, signature)) + field(10000, signedHeader)
        var data = Data("Cr24".utf8)
        withUnsafeBytes(of: UInt32(3).littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(header.count).littleEndian) { data.append(contentsOf: $0) }
        return (data + header + archive, CRXVerifier.extensionID(crxID))
    }
}
#endif
