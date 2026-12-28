import Foundation
import JellyfinKit
import VideoLibrary

public enum PlaybackError: LocalizedError {
    case noCompatibleStream
    case noPlayableVersion
    case serverNotConfirmed

    public var errorDescription: String? {
        switch self {
        case .noCompatibleStream: "Your server can’t make this play on this device."
        case .noPlayableVersion: "Your server has no playable version of this."
        case .serverNotConfirmed: "Couldn’t confirm your server. Check your connection and try again."
        }
    }
}

/// How one film or episode will play: the address and what the server said about it. The address
/// carries the token, so it is never logged or put in an error.
public struct PlaybackPlan: Sendable {
    public enum Method: String, Sendable { case directPlay = "DirectPlay", transcode = "Transcode" }

    public let url: URL
    public let method: Method
    public let version: MediaVersion
    public let versions: [MediaVersion]
    public let playSessionID: String
    public let audioIndex: Int?
    /// The subtitle asked for: shown from the manifest (text) or burned in (picture). Nil for none.
    public let subtitleIndex: Int?
}

/// Where a stream address may point.
public enum PlaybackURL {
    /// A path on the server itself: no other host, no backslash tricks.
    public static func isServerPath(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.hasPrefix("//") && !path.contains("\\")
    }

    /// The server's address plus `path`, with the token added unless the server put one there.
    public static func withToken(server: URL, path: String, token: String) -> URL? {
        guard isServerPath(path) else { return nil }
        var base = server.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var address = base + path
        if address.range(of: #"[?&](api_key|apikey|ApiKey)="#, options: .regularExpression) == nil {
            let encoded = token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            address += (address.contains("?") ? "&" : "?") + "api_key=" + encoded
        }
        guard let url = URL(string: address), url.host() == server.host(), url.scheme == server.scheme, url.port == server.port else { return nil }
        return url
    }
}

public struct PlanOptions: Sendable {
    public var audioIndex: Int?
    /// A subtitle to start with, or nil for none.
    public var subtitleIndex: Int?
    public var versionID: String?
    public var maxBitrate: Int = AppleProfile.defaultMaxBitrate
    /// Skip direct play (it failed, or a subtitle needs the manifest).
    public var noDirectPlay = false

    public init(audioIndex: Int? = nil, subtitleIndex: Int? = nil, versionID: String? = nil, maxBitrate: Int = AppleProfile.defaultMaxBitrate, noDirectPlay: Bool = false) {
        self.audioIndex = audioIndex
        self.subtitleIndex = subtitleIndex
        self.versionID = versionID
        self.maxBitrate = maxBitrate
        self.noDirectPlay = noDirectPlay
    }
}

public extension LibraryClient {
    /// Asks the server how to play, and builds the address. A text subtitle that the file can't
    /// carry by itself turns direct play off, so it arrives in the HLS manifest.
    func plan(itemID: String, options: PlanOptions, deviceID: String) async throws -> PlaybackPlan {
        var options = options
        var reply = try await playbackInfo(itemID: itemID, options: options)
        if let index = options.subtitleIndex, !options.noDirectPlay,
           let version = Self.versions(reply).first(where: { $0.id == options.versionID }) ?? Self.versions(reply).first,
           let track = version.subtitles.first(where: { $0.index == index }), track.isText, !track.isEmbeddedInMP4, version.supportsDirectPlay {
            options.noDirectPlay = true
            reply = try await playbackInfo(itemID: itemID, options: options)
        }
        guard let token = await mediaToken() else { throw PlaybackError.serverNotConfirmed }
        return try Self.choose(reply, itemID: itemID, options: options, server: session.serverURL, token: token, deviceID: deviceID)
    }

    /// Fetch available tracks only when the viewer opens streaming options.
    func streamVersions(itemID: String, maxBitrate: Int) async throws -> [MediaVersion] {
        let reply = try await playbackInfo(itemID: itemID, options: PlanOptions(maxBitrate: maxBitrate))
        return Self.versions(reply)
    }

    private func playbackInfo(itemID: String, options: PlanOptions) async throws -> PlaybackInfoResponse {
        let profile = AppleProfile.make(maxBitrate: options.maxBitrate)
        let body = PlaybackInfoDto(
            allowAudioStreamCopy: true, allowVideoStreamCopy: true, audioStreamIndex: options.audioIndex,
            deviceProfile: profile, enableDirectPlay: !options.noDirectPlay, enableDirectStream: true, enableTranscoding: true,
            isAlwaysBurnInSubtitleWhenTranscoding: false, isAutoOpenLiveStream: false, maxStreamingBitrate: options.maxBitrate,
            mediaSourceID: options.versionID, subtitleStreamIndex: options.subtitleIndex ?? -1, userID: session.userID
        )
        return try await client.send(Paths.getPostedPlaybackInfo(itemID: itemID, body)) { $0.timeoutInterval = 20 }.value
    }

    private static func versions(_ reply: PlaybackInfoResponse) -> [MediaVersion] {
        (reply.mediaSources ?? []).prefix(20).compactMap(MediaVersion.init)
    }

    /// Picks how to play from the server's answer (`choosePlan` in `src/player/playback.ts`).
    static func choose(_ reply: PlaybackInfoResponse, itemID: String, options: PlanOptions, server: URL, token: String, deviceID: String) throws -> PlaybackPlan {
        let versions = versions(reply)
        let selected = options.versionID.map { id in versions.first { $0.id == id } } ?? versions.first
        guard let version = selected else {
            throw reply.errorCode == .noCompatibleStream ? PlaybackError.noCompatibleStream : PlaybackError.noPlayableVersion
        }
        let session = Short.safeID(reply.playSessionID) ?? ""
        let audio = options.audioIndex ?? version.defaultAudio
        if version.supportsDirectPlay, !options.noDirectPlay {
            var query = URLComponents()
            query.queryItems = [
                .init(name: "static", value: "true"), .init(name: "mediaSourceId", value: version.id),
                .init(name: "deviceId", value: deviceID), .init(name: "playSessionId", value: session),
            ] + (version.eTag.map { [.init(name: "tag", value: $0)] } ?? [])
            let container = version.container?.split(separator: ",").first.map(String.init) ?? "mp4"
            let ext = container.wholeMatch(of: /[a-z0-9]{1,8}/) == nil ? "mp4" : container
            guard let url = PlaybackURL.withToken(server: server, path: "/Videos/\(itemID)/stream.\(ext)?\(query.percentEncodedQuery ?? "")", token: token) else {
                throw PlaybackError.noPlayableVersion
            }
            return PlaybackPlan(url: url, method: .directPlay, version: version, versions: versions, playSessionID: session, audioIndex: audio, subtitleIndex: options.subtitleIndex)
        }
        guard let path = version.transcodingPath, let url = PlaybackURL.withToken(server: server, path: path, token: token) else {
            throw PlaybackError.noCompatibleStream
        }
        return PlaybackPlan(url: url, method: .transcode, version: version, versions: versions, playSessionID: session, audioIndex: audio, subtitleIndex: options.subtitleIndex)
    }

    /// Intro, recap, preview and credits spans. A server without them gives none.
    func segments(itemID: String) async -> [Segment] {
        guard let reply = try? await client.send(Paths.getItemSegments(itemID: itemID, includeSegmentTypes: [.intro, .recap, .preview, .outro])).value else { return [] }
        return Segment.from(reply.items ?? [])
    }

    struct Report: Sendable {
        public var itemID: String
        public var plan: PlaybackPlan
        public var seconds: Double
        public var isPaused: Bool
        public init(itemID: String, plan: PlaybackPlan, seconds: Double, isPaused: Bool) {
            self.itemID = itemID
            self.plan = plan
            self.seconds = seconds
            self.isPaused = isPaused
        }

        var state: PlaybackStateInfo {
            PlaybackStateInfo(
                audioStreamIndex: plan.audioIndex, canSeek: true, isPaused: isPaused, itemID: itemID,
                mediaSourceID: plan.version.id, playMethod: plan.method == .directPlay ? .directPlay : .transcode,
                playSessionID: plan.playSessionID, positionTicks: Segment.ticks(seconds), subtitleStreamIndex: plan.subtitleIndex ?? -1
            )
        }
    }

    /// Reports are best effort: a failure never interrupts the film.
    func reportStart(_ report: Report) async { _ = try? await client.send(Paths.reportPlaybackStart(report.state)) { $0.timeoutInterval = 4 } }
    func reportProgress(_ report: Report) async { _ = try? await client.send(Paths.reportPlaybackProgress(report.state)) { $0.timeoutInterval = 4 } }
    func reportStop(_ report: Report) async {
        let stop = PlaybackStopInfo(itemID: report.itemID, mediaSourceID: report.plan.version.id, playSessionID: report.plan.playSessionID, positionTicks: Segment.ticks(report.seconds))
        _ = try? await client.send(Paths.reportPlaybackStopped(stop)) { $0.timeoutInterval = 6 }
    }
}

/// An intro, recap, preview or credits span.
public struct Segment: Hashable, Sendable {
    public enum Kind: Sendable { case intro, recap, preview, outro }
    public let kind: Kind
    public let start: Double
    public let end: Double

    public var skipLabel: String {
        switch kind {
        case .intro: "Skip Intro"
        case .recap: "Skip Recap"
        case .preview: "Skip Preview"
        case .outro: "Skip Credits"
        }
    }

    static func from(_ items: [MediaSegmentDto]) -> [Segment] {
        items.prefix(50).compactMap { dto -> Segment? in
            let kind: Kind
            switch dto.type {
            case .intro: kind = .intro
            case .recap: kind = .recap
            case .preview: kind = .preview
            case .outro: kind = .outro
            default: return nil
            }
            guard let start = dto.startTicks, let end = dto.endTicks, start >= 0, end > start, end <= 1_000_000_000_000_000 else { return nil }
            return Segment(kind: kind, start: Double(start) / 10_000_000, end: Double(end) / 10_000_000)
        }.sorted { $0.start < $1.start }
    }

    /// The span the position is in, with a second of grace at the end.
    public static func active(_ segments: [Segment], at seconds: Double) -> Segment? {
        segments.first { seconds >= $0.start && seconds < $0.end - 1 }
    }

    static func ticks(_ seconds: Double) -> Int {
        seconds.isFinite ? max(0, Int((seconds * 10_000_000).rounded())) : 0
    }
}
