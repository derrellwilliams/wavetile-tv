import Foundation
import VideoLibrary

/// A film or episode saved to the phone, or on its way (`Saved` in `src/downloads/plan.ts`).
public struct DownloadRecord: Identifiable, Hashable, Sendable, Codable {
    public enum State: String, Sendable, Codable { case queued, running, paused, done, failed }
    /// The server's own file, or a conversion the phone can play.
    public enum Kind: String, Sendable, Codable { case original, converted }

    /// The item's ID.
    public let id: String
    public var item: VideoItem
    public var kind: Kind
    public var state: State
    /// The file's name in the download folder, made from the ID (`DownloadRules.fileName`).
    public let fileName: String
    /// The version on the server: asked for when downloading, and for its subtitles.
    public let versionID: String
    /// What a conversion is made at (an original ignores it).
    public var quality: DownloadQuality
    public var bytes: Int64 = 0
    /// The size the server gave; 0 for a conversion, which has no length until it ends.
    public var total: Int64 = 0
    /// The planned size, for the "will it fit" check and a conversion's progress.
    public var estimate: Int64
    /// Text subtitle tracks whose cues are saved beside the file.
    public var subtitles: [SubtitleTrack] = []
    /// Where watching stopped on the phone, in seconds.
    public var position: Double?
    public let addedAt: Date
    /// Why it failed, in words.
    public var note: String?

    public init(item: VideoItem, kind: Kind, versionID: String, container: String?, quality: DownloadQuality, estimate: Int64, addedAt: Date = Date()) {
        id = item.id
        self.item = item
        self.kind = kind
        state = .queued
        fileName = DownloadRules.fileName(id: item.id, kind: kind, container: container)
        self.versionID = versionID
        self.quality = quality
        self.estimate = estimate
        self.addedAt = addedAt
    }

    /// How far along: bytes of the known size, else of the estimate (never quite 1 until done).
    public var progress: Double {
        if state == .done { return 1 }
        let whole = total > 0 ? total : estimate
        guard whole > 0 else { return 0 }
        return min(0.99, Double(bytes) / Double(whole))
    }

    public var isFinished: Bool { state == .done }
    /// Waiting or moving.
    public var isUnderway: Bool { state == .queued || state == .running }

    enum CodingKeys: String, CodingKey {
        case id, item, kind, state, fileName, versionID, quality, bytes, total, estimate, subtitles, position, addedAt, note
    }

    /// Re-checked on the way in: the ID and file name reach the file system.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        item = try values.decode(VideoItem.self, forKey: .item)
        id = try values.decode(String.self, forKey: .id)
        fileName = try values.decode(String.self, forKey: .fileName)
        // The name must be the one made from this ID, so a damaged index can't point at another file.
        guard id == item.id, DownloadRules.isSafeFileName(fileName),
              fileName.split(separator: ".").first.map(String.init) == DownloadRules.fileName(id: id, kind: .converted, container: nil).split(separator: ".").first.map(String.init) else {
            throw DecodingError.dataCorruptedError(forKey: .fileName, in: values, debugDescription: "unsafe")
        }
        versionID = try values.decode(String.self, forKey: .versionID)
        guard versionID.wholeMatch(of: /[A-Za-z0-9_-]{1,128}/) != nil else {
            throw DecodingError.dataCorruptedError(forKey: .versionID, in: values, debugDescription: "unsafe")
        }
        quality = (try? values.decodeIfPresent(DownloadQuality.self, forKey: .quality)) ?? .standard
        kind = try values.decode(Kind.self, forKey: .kind)
        state = try values.decode(State.self, forKey: .state)
        bytes = max(0, try values.decodeIfPresent(Int64.self, forKey: .bytes) ?? 0)
        total = max(0, try values.decodeIfPresent(Int64.self, forKey: .total) ?? 0)
        estimate = max(0, try values.decodeIfPresent(Int64.self, forKey: .estimate) ?? 0)
        subtitles = Array((try values.decodeIfPresent([SubtitleTrack].self, forKey: .subtitles) ?? []).prefix(100))
        position = try values.decodeIfPresent(Double.self, forKey: .position).flatMap { $0.isFinite && $0 >= 0 && $0 < 1_000_000 ? $0 : nil }
        addedAt = try values.decode(Date.self, forKey: .addedAt)
        note = try values.decodeIfPresent(String.self, forKey: .note).map { String($0.prefix(300)) }
    }
}

/// Download quality for files the phone can't play as they are. Playable files always come as
/// the original.
public enum DownloadQuality: String, CaseIterable, Sendable, Codable {
    /// 720p at 4 Mbps: about 1.8 GB for a two-hour film. Same as the tablet.
    case standard
    /// 1080p at 10 Mbps: about 4.5 GB for a two-hour film.
    case high

    public var title: String {
        switch self {
        case .standard: "Standard (720p)"
        case .high: "High (1080p)"
        }
    }

    public var videoBitrate: Int { self == .high ? 10_000_000 : 4_000_000 }
    public var audioBitrate: Int { 192_000 }
    public var maxWidth: Int { self == .high ? 1920 : 1280 }
}

/// Watching progress made on the phone, kept until the server can take it.
public struct PendingProgress: Hashable, Sendable, Codable {
    public let id: String
    public let seconds: Double
    /// Watched to (nearly) the end, so the server marks it watched.
    public let finished: Bool
    public let at: Date

    public init(id: String, seconds: Double, finished: Bool, at: Date = Date()) {
        self.id = id
        self.seconds = seconds
        self.finished = finished
        self.at = at
    }
}

/// The rules, kept free of the device so they can be tested (`src/downloads/plan.ts`).
public enum DownloadRules {
    /// Room left over so the phone never fills to the last byte.
    public static let spareBytes: Int64 = 2_000_000_000

    /// Whether `need` bytes fit in `free`, once unfinished downloads have taken their share.
    public static func fits(_ need: Int64, free: Int64, list: [DownloadRecord]) -> Bool {
        let owed = list.reduce(Int64(0)) { sum, entry in
            entry.state == .done || entry.state == .failed ? sum : sum + max(0, entry.estimate - entry.bytes)
        }
        return need + owed + spareBytes <= free
    }

    /// A name made from the item's ID, so nothing from the server's text reaches the file system.
    public static func fileName(id: String, kind: DownloadRecord.Kind, container: String?) -> String {
        let safe = String(id.filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "-" }.prefix(64))
        let first = container?.split(separator: ",").first.map { $0.lowercased() } ?? ""
        let ext = kind == .original && ["mp4", "m4v", "mov"].contains(first) ? first : "mp4"
        return "\(safe.isEmpty ? "item" : safe).\(ext)"
    }

    public static func isSafeFileName(_ name: String) -> Bool {
        name.wholeMatch(of: /[A-Za-z0-9-]{1,64}\.(mp4|m4v|mov)/) != nil
    }

    /// The size to expect: the file's own for an original, runtime × bitrate for a conversion.
    public static func estimate(kind: DownloadRecord.Kind, fileBytes: Int?, seconds: Double?, quality: DownloadQuality) -> Int64 {
        if kind == .original, let fileBytes, fileBytes > 0 { return Int64(fileBytes) }
        let length = seconds.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 7200
        return Int64(length * Double(quality.videoBitrate + quality.audioBitrate) / 8)
    }

    /// The most a transfer may write before it's stopped: a conversion that never ends would
    /// otherwise fill the phone.
    public static func limit(for record: DownloadRecord) -> Int64 {
        let whole = max(record.total, record.estimate)
        return whole + whole / 2 + 500_000_000
    }

    /// The one transfer at a time: the first queued, unless one is already moving. One at a time
    /// keeps the server to one conversion.
    public static func nextToStart(_ list: [DownloadRecord]) -> DownloadRecord? {
        guard !list.contains(where: { $0.state == .running }) else { return nil }
        return list.first { $0.state == .queued }
    }

    /// Past this share counts as watched (the server's own rule is 90%).
    public static let finishedAt = 0.9

    public static func isFinished(seconds: Double, duration: Double?) -> Bool {
        guard let duration, duration > 0, seconds.isFinite else { return false }
        return seconds / duration >= finishedAt
    }

    /// One entry per item, the newest wins; at most 200 kept.
    public static func queue(_ list: [PendingProgress], _ entry: PendingProgress) -> [PendingProgress] {
        Array((list.filter { $0.id != entry.id } + [entry]).suffix(200))
    }

    /// Where a download starts: the later of the phone's place and the server's.
    public static func startPosition(saved: Double?, server: Double?) -> Double {
        max(saved ?? 0, server ?? 0)
    }

    /// Episodes worth adding: not saved yet, and unwatched when asked.
    public static func toSave(_ episodes: [VideoItem], have: Set<String>, onlyUnwatched: Bool) -> [VideoItem] {
        episodes.filter { !have.contains($0.id) && $0.isPlayable && (!onlyUnwatched || !$0.isPlayed) }
    }

    /// "1.8 GB", "640 MB".
    public static func sizeText(_ bytes: Int64) -> String {
        if bytes >= 1_000_000_000 { return String(format: "%.1f GB", Double(bytes) / 1e9) }
        return "\(max(1, Int((Double(bytes) / 1e6).rounded()))) MB"
    }

    /// The Downloads tab's tiles: a film alone, a show's episodes together in order. Newest first.
    public static func groups(_ list: [DownloadRecord]) -> [DownloadGroup] {
        var groups: [String: DownloadGroup] = [:]
        var order: [String] = []
        for entry in list {
            let seriesID = entry.item.kind == .episode ? entry.item.seriesID : nil
            let key = seriesID.map { "show:\($0)" } ?? "item:\(entry.id)"
            if groups[key] == nil {
                groups[key] = DownloadGroup(id: key, seriesID: seriesID, entries: [])
                order.append(key)
            }
            groups[key]?.entries.append(entry)
        }
        var out = order.compactMap { groups[$0] }
        for index in out.indices where out[index].seriesID != nil {
            out[index].entries.sort { ($0.item.season ?? 0, $0.item.episode ?? 0) < ($1.item.season ?? 0, $1.item.episode ?? 0) }
        }
        return out.sorted { $0.newest > $1.newest }
    }
}

public struct DownloadGroup: Identifiable, Hashable, Sendable {
    public let id: String
    /// The show's ID when this is a show's episodes.
    public let seriesID: String?
    public var entries: [DownloadRecord]

    public var newest: Date { entries.map(\.addedAt).max() ?? .distantPast }
    public var bytes: Int64 { entries.reduce(0) { $0 + ($1.isFinished ? $1.bytes : 0) } }
}
