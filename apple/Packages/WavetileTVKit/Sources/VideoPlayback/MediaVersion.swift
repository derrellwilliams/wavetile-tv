import Foundation
import JellyfinKit
import VideoLibrary

public struct AudioTrack: Identifiable, Hashable, Sendable {
    public let index: Int
    public let label: String
    public var id: Int { index }
}

/// One version of a film as the server describes it (`toSource` in `src/player/playback.ts`).
public struct MediaVersion: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String?
    public let eTag: String?
    public let supportsDirectPlay: Bool
    /// A path on the server, checked to stay on it.
    public let transcodingPath: String?
    public let seconds: Double?
    public let audio: [AudioTrack]
    public let defaultAudio: Int?
    public let subtitles: [SubtitleTrack]
    public let defaultSubtitle: Int?
    public let container: String?
    /// "hevc 2160p DOVIWithHDR10".
    public let video: String?
    public let size: Int?

    public init?(_ info: MediaSourceInfo) {
        guard let id = Short.safeID(info.id) else { return nil }
        self.id = id
        name = Short.text(info.name, 60)
        eTag = Short.safeID(info.eTag)
        supportsDirectPlay = info.isSupportsDirectPlay == true
        let path = info.transcodingURL
        transcodingPath = path.flatMap { $0.count < 4000 && PlaybackURL.isServerPath($0) ? $0 : nil }
        seconds = info.runTimeTicks.flatMap { (1...1_000_000_000_000_000).contains($0) ? Double($0) / 10_000_000 : nil }
        let streams = Array((info.mediaStreams ?? []).prefix(200))
        var audio: [AudioTrack] = []
        var video: String?
        for stream in streams {
            guard let index = stream.index, (0...1000).contains(index) else { continue }
            if stream.type == .audio {
                audio.append(AudioTrack(index: index, label: Short.text(stream.displayTitle, 80) ?? Short.text(stream.language, 12).map(languageName) ?? "Track \(audio.count + 1)"))
            } else if stream.type == .video, video == nil {
                video = [Short.text(stream.codec, 20), stream.height.flatMap { (1...10_000).contains($0) ? "\($0)p" : nil }, stream.videoRangeType.map(\.rawValue)]
                    .compactMap(\.self).joined(separator: " ")
            }
        }
        self.audio = audio
        self.video = video
        defaultAudio = info.defaultAudioStreamIndex.flatMap { (0...1000).contains($0) ? $0 : nil }
        subtitles = SubtitleTrack.from(streams)
        defaultSubtitle = info.defaultSubtitleStreamIndex.flatMap { (0...1000).contains($0) ? $0 : nil }
        container = Short.text(info.container, 40)
        size = info.size.flatMap { (1...10_000_000_000_000).contains($0) ? $0 : nil }
    }

    /// A line for the version menu: its name, else what it's made of.
    public func label(position: Int) -> String {
        let parts = [video, container?.split(separator: ",").first.map { $0.uppercased() }, size.map { String(format: "%.1f GB", Double($0) / 1e9) }]
            .compactMap(\.self)
        return [name ?? "Version \(position + 1)", parts.joined(separator: " · ")].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }
}

enum Short {
    static func text(_ value: String?, _ max: Int) -> String? {
        ServerText.nonBlank(value).map { String($0.prefix(max)) }
    }

    static func safeID(_ value: String?) -> String? {
        value.flatMap { $0.wholeMatch(of: /[A-Za-z0-9_-]{1,128}/) == nil ? nil : $0 }
    }
}
