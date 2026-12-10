import AVFoundation
import CoreVideo
import Foundation
import IKCEFBridge

/// Ikago's private CEF decodes H.264, HEVC and AAC through macOS: the codec queries say yes, and an H.264 + AAC MP4
/// written here plays, both as a plain `<video src>` and through Media Source, with frames and audio actually decoded.
@MainActor
enum CEFCodecChecks {
    private static let types = ["video/mp4; codecs=\"avc1.640028\"", "video/mp4; codecs=\"hvc1.1.6.L93.B0\"",
                                "audio/mp4; codecs=\"mp4a.40.2\"", "audio/mp4; codecs=\"mp4a.40.5\"", "audio/mp4; codecs=\"mp4a.40.29\""]
    /// What `MediaSource` is given for the fixture: its own H.264 High and AAC-LC.
    private static let fixtureType = "video/mp4; codecs=\"avc1.640028,mp4a.40.2\""

    static func run(_ page: IKCEFPage, context: Int) async throws {
        let supported = try await call(page, context, """
            function (types) { return types.map(type => ({type, mse: MediaSource.isTypeSupported(type),
              play: document.createElement('video').canPlayType(type)})) }
            """, [types]) as? [[String: Any]] ?? []
        for entry in supported where entry["mse"] as? Bool != true || (entry["play"] as? String ?? "").isEmpty {
            throw CEFError.script("Chromium reports no support for \(entry["type"] as? String ?? "?") with platform codecs.")
        }
        guard supported.count == types.count else { throw CEFError.script("The codec query returned no answer.") }

        let bytes = try await makeFixture()
        guard bytes.count > 1000 else { throw CEFError.script("The codec fixture is empty.") }

        // The bytes and the type go in as arguments; the script is a constant.
        let result = try await call(page, context, Self.playScript, [bytes.base64EncodedString(), fixtureType]) as? [String: Any] ?? [:]
        for mode in ["progressive", "mse"] {
            guard let report = result[mode] as? [String: Any] else {
                throw CEFError.script("The \(mode) codec playback gave no result: \(result["error"] as? String ?? "no report").")
            }
            guard report["error"] == nil, let time = report["time"] as? Double, time > 0.3,
                  let frames = report["frames"] as? Double, frames > 0, report["width"] as? Double == 320,
                  let audio = report["audio"] as? Double, audio > 0 else {
                throw CEFError.script("\(mode) playback of H.264 + AAC did not decode: \(report)")
            }
        }
        try CEFHiddenServiceChecks.noVisibleChromiumWindows()
        print("CEF_CODECS_OK h264 hevc aac-queries progressive-playback mse-playback frames-decoded audio-decoded")
    }

    /// Plays the MP4 twice (a Blob URL, then Media Source) and reports what Chromium decoded. The bytes are a fragmented
    /// MP4, so Media Source takes them whole. Audio is counted by Chromium's own decoded-byte counter.
    private static let playScript = """
        async function (base64, type) {
          const bytes = Uint8Array.from(atob(base64), c => c.charCodeAt(0));
          const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
          const play = async (video, label) => {
            video.volume = 0.005;
            document.body.append(video);
            try {
              await video.play();
              const deadline = performance.now() + 15000;
              while (performance.now() < deadline && !video.error && video.currentTime < 1) await sleep(50);
              return {time: video.currentTime, width: video.videoWidth, error: video.error ? video.error.message || String(video.error.code) : undefined,
                frames: video.getVideoPlaybackQuality().totalVideoFrames, audio: video.webkitAudioDecodedByteCount};
            } catch (error) { return {error: String(error)}; }
            finally { video.remove(); URL.revokeObjectURL(video.src); }
          };
          const result = {};
          const progressive = document.createElement('video');
          progressive.src = URL.createObjectURL(new Blob([bytes], {type: 'video/mp4'}));
          result.progressive = await play(progressive);
          const source = new MediaSource(), streamed = document.createElement('video');
          streamed.src = URL.createObjectURL(source);
          const opened = new Promise(resolve => source.addEventListener('sourceopen', resolve, {once: true}));
          const playing = play(streamed);
          await opened;
          try {
            const buffer = source.addSourceBuffer(type);
            const updated = new Promise(resolve => buffer.addEventListener('updateend', resolve, {once: true}));
            buffer.appendBuffer(bytes);
            await updated;
            source.endOfStream();
            // The first frame sits just after zero (the encoder's delay): start where the data starts.
            if (buffer.buffered.length) streamed.currentTime = buffer.buffered.start(0);
          } catch (error) { result.error = String(error); }
          result.mse = await playing;
          return result;
        }
        """

    private static func call(_ page: IKCEFPage, _ context: Int, _ function: String, _ arguments: [Any]) async throws -> Any? {
        let result = try await CEFSmoke.method(page, "Runtime.callFunctionOn", ["functionDeclaration": function,
            "executionContextId": context, "arguments": arguments.map { ["value": $0] },
            "returnByValue": true, "awaitPromise": true, "userGesture": true])
        guard result["exceptionDetails"] == nil else { throw CEFError.script("The codec fixture script failed: \(result["exceptionDetails"] ?? "")") }
        return (result["result"] as? [String: Any])?["value"]
    }

    // MARK: The fixture

    private static let width = 320, height = 240, framesPerSecond = 20, sampleRate = 44100.0

    /// Collects the writer's initialization and media segments, which together are one fragmented MP4.
    private final class Segments: NSObject, AVAssetWriterDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        var bytes: Data { lock.withLock { data } }
        func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData segment: Data, segmentType: AVAssetSegmentType) {
            lock.withLock { data.append(segment) }
        }
    }

    /// Two seconds of a moving gradient (H.264 High) and a 440 Hz tone (AAC-LC) as a fragmented MP4: it plays as a
    /// file, and Media Source takes it whole.
    private static func makeFixture() async throws -> Data {
        let segments = Segments()
        let writer = AVAssetWriter(contentType: .mpeg4Movie)
        writer.outputFileTypeProfile = .mpeg4AppleHLS
        writer.preferredOutputSegmentInterval = CMTime(seconds: 1, preferredTimescale: 600)
        writer.initialSegmentStartTime = .zero
        writer.delegate = segments
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        var description = AudioStreamBasicDescription(mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked, mBytesPerPacket: 2,
            mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                       magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        guard let format else { throw CEFError.script("The codec fixture has no audio format.") }
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000], sourceFormatHint: format)
        guard writer.canAdd(video), writer.canAdd(audio) else { throw CEFError.script("The codec fixture writer refused its inputs.") }
        writer.add(video)
        writer.add(audio)
        guard writer.startWriting() else { throw CEFError.script("The codec fixture writer failed: \(writer.error?.localizedDescription ?? "")") }
        writer.startSession(atSourceTime: .zero)

        // All the audio first, then the video: the writer interleaves the two itself, but waits for the other track
        // when they are fed in turn, and this is two seconds of sound.
        for chunk in 0..<20 {
            try await ready(audio, writer)
            guard audio.append(try tone(chunk * Int(sampleRate / 10), count: Int(sampleRate / 10), format: format)) else {
                throw CEFError.script("The codec fixture rejected audio: \(writer.error?.localizedDescription ?? "")")
            }
        }
        audio.markAsFinished()
        for frame in 0..<framesPerSecond * 2 {
            guard let pool = adaptor.pixelBufferPool else { throw CEFError.script("The codec fixture has no pixel pool.") }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw CEFError.script("The codec fixture ran out of pixel buffers.") }
            paint(buffer, frame: frame)
            try await ready(video, writer)
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: Int32(framesPerSecond))) else {
                throw CEFError.script("The codec fixture rejected a frame: \(writer.error?.localizedDescription ?? "")")
            }
        }
        video.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw CEFError.script("The codec fixture was not written: \(writer.error?.localizedDescription ?? "")") }
        return segments.bytes
    }

    private static func ready(_ input: AVAssetWriterInput, _ writer: AVAssetWriter) async throws {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw CEFError.script("The codec fixture writer stopped: \(writer.error?.localizedDescription ?? "")") }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private static func paint(_ buffer: CVPixelBuffer, frame: Int) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else { return }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let pixel = base + y * stride + x * 4
                pixel[0] = UInt8((x + frame * 6) % 256)
                pixel[1] = UInt8((y * 255 / height + frame * 3) % 256)
                pixel[2] = UInt8(255 - (x + y) / 3)
                pixel[3] = 255
            }
        }
    }

    /// `count` frames of a 440 Hz sine starting at frame `start`, as linear PCM for the AAC encoder.
    private static func tone(_ start: Int, count: Int, format: CMAudioFormatDescription) throws -> CMSampleBuffer {
        let samples = (0..<count).map { Int16(sin(2 * Double.pi * 440 * Double(start + $0) / sampleRate) * 16000) }
        let length = count * MemoryLayout<Int16>.size
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: length, flags: 0, blockBufferOut: &block)
        guard let block, samples.withUnsafeBytes({
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: length)
        }) == kCMBlockBufferNoErr else { throw CEFError.script("The codec fixture could not hold its audio.") }
        var buffer: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: format,
            sampleCount: count, presentationTimeStamp: CMTime(value: Int64(start), timescale: Int32(sampleRate)),
            packetDescriptions: nil, sampleBufferOut: &buffer)
        guard let buffer else { throw CEFError.script("The codec fixture could not make its audio.") }
        return buffer
    }
}
