#if os(iOS)
import AVFoundation
import Testing
@testable import VideoDownloads

struct CaptionMovieTests {
    @Test func overlapAndOffset() throws {
        let track = [Cue(start: 1, end: 3, text: "One"), Cue(start: 2, end: 4, text: "Two")]
        let samples = try CaptionMovie.timeline(track, offset: -0.5)
        #expect(samples.map(\.0) == [500, 1000, 1000, 1000])
        #expect(samples.map(\.1) == ["", "One", "One\nTwo", "Two"])
        #expect(throws: CaptionMovie.Failure.self) { try CaptionMovie.timeline(track, offset: .nan) }
    }

    @Test func nativeSubtitleAndOriginalVideo() async throws {
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: original) }
        let writer = try AVAssetWriter(url: original, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64
        ])
        let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
        let frame = CVReadOnlyPixelBuffer(unsafeBuffer: try #require(buffer))
        try await receiver.append(frame, with: .zero)
        try await receiver.append(frame, with: CMTime(seconds: 2, preferredTimescale: 600))
        receiver.finish()
        await writer.finishWriting()
        let before = try Data(contentsOf: original)
        let url = try await CaptionMovie.prepare(original, cues: [Cue(start: 0.2, end: 1.5, text: "Test")], offset: 0, size: 1)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try Data(contentsOf: original) == before)
        let asset = AVURLAsset(url: url)
        let playable = try await asset.load(.isPlayable)
        #expect(playable)
        let group = try await asset.loadMediaSelectionGroup(for: .legible)
        let options = group?.options.filter { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
        #expect(options?.count == 1)
        #expect(options?.first?.mediaType == .subtitle)
        let subtitles = try await asset.loadTracks(withMediaType: .subtitle)
        let track = try #require(subtitles.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        let samples = reader.outputProvider(for: output)
        try reader.start()
        var textFound = false
        while let sample = try await samples.next() {
            if sample.presentationTimeStamp.seconds == 0.2 { textFound = true }
        }
        #expect(textFound)
        let video = try await asset.loadTracks(withMediaType: .video)
        #expect(video.count == 1)
    }
}
#endif
