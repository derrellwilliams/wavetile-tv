import Foundation
import Get
import JellyfinKit
import VideoLibrary
import VideoPlayback

public enum DownloadError: LocalizedError {
    case notPlayable
    case noRoom
    case serverNotConfirmed

    public var errorDescription: String? {
        switch self {
        case .notPlayable: "Your server has no version of this to download."
        case .noRoom: "There isn’t room on this iPhone for this."
        case .serverNotConfirmed: "Couldn’t confirm your server. Check your connection and try again."
        }
    }
}

public extension LibraryClient {
    /// Asks the server how this iPhone would play it: the original file when it plays as it is,
    /// otherwise a conversion. Text subtitle tracks are listed so their cues can be saved too.
    func prepareDownload(_ item: VideoItem, quality: DownloadQuality, deviceID: String) async throws -> DownloadRecord {
        let plan: PlaybackPlan
        do {
            plan = try await self.plan(itemID: item.id, options: PlanOptions(maxBitrate: AppleProfile.defaultMaxBitrate), deviceID: deviceID)
        } catch PlaybackError.serverNotConfirmed {
            throw DownloadError.serverNotConfirmed
        } catch is PlaybackError {
            throw DownloadError.notPlayable
        }
        let version = plan.version
        let kind: DownloadRecord.Kind = plan.method == .directPlay ? .original : .converted
        var record = DownloadRecord(
            item: item, kind: kind, versionID: version.id, container: version.container, quality: quality,
            estimate: DownloadRules.estimate(kind: kind, fileBytes: version.size, seconds: version.seconds, quality: quality)
        )
        if kind == .original, let size = version.size { record.total = Int64(size) }
        record.subtitles = version.subtitles.filter(\.isText)
        return record
    }

    /// The transfer's request, with the token in a header (never the address). Nil until the
    /// server has proved itself.
    func downloadRequest(_ record: DownloadRecord, deviceID: String) async -> URLRequest? {
        guard let headers = await mediaHeaders(),
              let url = Self.downloadURL(server: session.serverURL, record: record, deviceID: deviceID) else { return nil }
        var request = URLRequest(url: url)
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        return request
    }

    /// The original through `/Items/{id}/Download` (needs "Allow media downloads" for the user),
    /// or a conversion to H.264 and stereo AAC in one MP4, subtitles left out (they're saved apart).
    static func downloadURL(server: URL, record: DownloadRecord, deviceID: String) -> URL? {
        let quality = record.quality
        let safe = { (id: String) in id.wholeMatch(of: /[A-Za-z0-9_-]{1,128}/) != nil }
        guard safe(record.id), safe(record.versionID) else { return nil }
        let path: String
        var query: [URLQueryItem] = [.init(name: "mediaSourceId", value: record.versionID)]
        switch record.kind {
        case .original:
            path = "/Items/\(record.id)/Download"
        case .converted:
            path = "/Videos/\(record.id)/stream.mp4"
            query += [
                .init(name: "deviceId", value: deviceID),
                .init(name: "videoCodec", value: "h264"),
                .init(name: "audioCodec", value: "aac"),
                .init(name: "videoBitRate", value: String(quality.videoBitrate)),
                .init(name: "audioBitRate", value: String(quality.audioBitrate)),
                .init(name: "maxAudioChannels", value: "2"),
                .init(name: "maxWidth", value: String(quality.maxWidth)),
                .init(name: "subtitleMethod", value: "Drop"),
            ]
        }
        var base = server.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var components = URLComponents(string: base + path)
        components?.queryItems = query
        guard let url = components?.url, url.host() == server.host(), url.scheme == server.scheme, url.port == server.port else { return nil }
        return url
    }

    /// One text track's cues, for watching offline. A track the server can't convert gives none.
    func subtitleCues(itemID: String, versionID: String, index: Int) async throws -> [Cue] {
        let request = Request<Data>(path: "/Videos/\(itemID)/\(versionID)/Subtitles/\(index)/0/Stream.vtt")
        let data = try await client.send(request) { $0.timeoutInterval = 30 }.value
        guard data.count <= Cues.maxFile, let text = String(data: data, encoding: .utf8) else { return [] }
        return Cues.parseVTT(text)
    }

    /// Where watching stopped offline. The furthest place wins: a later one on the server stays.
    func sendProgress(_ entry: PendingProgress) async throws {
        if entry.finished {
            try await setPlayed(entry.id, true)
            return
        }
        let server = try await item(entry.id)
        guard !server.isPlayed, Double(server.resumeSeconds ?? 0) < entry.seconds else { return }
        let ticks = Int((entry.seconds * 10_000_000).rounded())
        _ = try await client.send(Paths.updateItemUserData(itemID: entry.id, userID: session.userID, UpdateUserItemDataDto(lastPlayedDate: entry.at, playbackPositionTicks: ticks)))
    }
}
