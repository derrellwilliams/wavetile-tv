import Foundation
import JellyfinKit

/// What Apple's player plays, told to Jellyfin: direct play for MP4, M4V and MOV with H.264 or
/// HEVC; everything else as HLS in fMP4 with the video copied where it can be. Text subtitles go
/// in the HLS manifest, so the system shows them (in Picture in Picture and over AirPlay too);
/// picture subtitles are burned in by the server.
public enum AppleProfile {
    public static let defaultMaxBitrate = 120_000_000

    static let textSubtitles = ["srt", "subrip", "vtt", "webvtt", "ass", "ssa", "sub", "ttml", "mov_text"]
    static let pictureSubtitles = ["pgssub", "pgs", "dvdsub", "dvbsub", "xsub"]
    /// Every kind of picture the Apple TV 4K and recent iPhones show: plain, HDR10, HLG and Dolby
    /// Vision with its compatible layers.
    static let ranges = "SDR|HDR10|HDR10Plus|HLG|DOVI|DOVIWithHDR10|DOVIWithHLG|DOVIWithSDR"

    public static func make(maxBitrate: Int = defaultMaxBitrate, name: String = "Wavetile TV Apple") -> DeviceProfile {
        func condition(_ type: ProfileConditionType, _ property: ProfileConditionValue, _ value: String, required: Bool = false) -> ProfileCondition {
            ProfileCondition(condition: type, isRequired: required, property: property, value: value)
        }
        var hls = TranscodingProfile(
            audioCodec: "aac,ac3,eac3", container: "mp4", context: .streaming, enableAudioVbrEncoding: true,
            enableSubtitlesInManifest: true, isBreakOnNonKeyFrames: true, isCopyTimestamps: false,
            isEstimateContentLength: false, maxAudioChannels: "8", minSegments: 2, segmentLength: 6, type: .video,
            videoCodec: "hevc,h264"
        )
        hls.protocol = .hls
        return DeviceProfile(
            codecProfiles: [
                CodecProfile(codec: "h264", conditions: [condition(.lessThanEqual, .videoLevel, "52"), condition(.notEquals, .isAnamorphic, "true")], type: .video),
                CodecProfile(codec: "h264", conditions: [condition(.equalsAny, .videoRangeType, "SDR")], type: .video),
                CodecProfile(codec: "hevc", conditions: [condition(.equalsAny, .videoRangeType, ranges)], type: .video),
                CodecProfile(conditions: [condition(.lessThanEqual, .audioChannels, "8")], type: .videoAudio),
            ],
            containerProfiles: [],
            directPlayProfiles: [
                DirectPlayProfile(audioCodec: "aac,ac3,eac3,alac,flac,mp3", container: "mp4,m4v,mov", type: .video, videoCodec: "h264,hevc"),
            ],
            maxStaticBitrate: maxBitrate,
            maxStreamingBitrate: maxBitrate,
            musicStreamingTranscodingBitrate: 192_000,
            name: name,
            subtitleProfiles: textSubtitles.map { SubtitleProfile(format: $0, method: .hls) }
                + [SubtitleProfile(format: "mov_text", method: .embed)]
                + pictureSubtitles.map { SubtitleProfile(format: $0, method: .encode) },
            transcodingProfiles: [hls]
        )
    }
}
