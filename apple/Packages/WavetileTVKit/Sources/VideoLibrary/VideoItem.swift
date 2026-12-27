import Foundation
import JellyfinKit

/// One image on the server: which item holds it, which kind, and the tag that names its version.
public struct Art: Hashable, Sendable {
    public enum Kind: String, Sendable { case primary = "Primary", backdrop = "Backdrop", thumb = "Thumb" }

    public let itemID: String
    public let kind: Kind
    public let tag: String

    /// Nil unless both look like what Jellyfin makes: they go into a URL.
    init?(_ itemID: String?, _ kind: Kind, _ tag: String?) {
        guard let itemID = Checked.id(itemID), let tag = Checked.tag(tag) else { return nil }
        self.itemID = itemID
        self.kind = kind
        self.tag = tag
    }
}

/// What the app keeps of a Jellyfin item. Everything the server sends is checked here, once, with
/// the same rules as `src/api/items.ts`: IDs and image tags go into URLs, so they must look like
/// IDs; text is cut to a sane length; numbers are range-checked.
public struct VideoItem: Identifiable, Hashable, Sendable {
    public enum Kind: Sendable { case movie, series, season, episode, collection }

    public let id: String
    public let kind: Kind
    public let name: String
    public let year: Int?
    /// How far through, 0 to 1, when partly watched.
    public let progress: Double?
    public let isPlayed: Bool
    public let seriesID: String?
    public let seriesName: String?
    public let season: Int?
    public let episode: Int?
    /// Portrait art; an episode has its show's.
    public let poster: Art?
    /// Landscape art: an episode's own still, or a backdrop.
    public let still: Art?

    public init?(_ dto: BaseItemDto) {
        guard let id = Checked.id(dto.id), let name = Checked.text(dto.name, max: 200) else { return nil }
        switch dto.type {
        case .movie: kind = .movie
        case .series: kind = .series
        case .season: kind = .season
        case .episode: kind = .episode
        case .boxSet: kind = .collection
        default: return nil
        }
        self.id = id
        self.name = name
        year = Checked.number(dto.productionYear, in: 1870...2200)
        season = Checked.number(dto.parentIndexNumber, in: 0...10_000)
        episode = Checked.number(dto.indexNumber, in: 0...100_000)
        seriesID = Checked.id(dto.seriesID)
        seriesName = Checked.text(dto.seriesName, max: 200)
        isPlayed = dto.userData?.isPlayed ?? false
        progress = dto.userData?.playedPercentage
            .flatMap { $0.isFinite && $0 > 0 && $0 <= 100 ? $0 / 100 : nil }

        let own = Art(id, .primary, dto.imageTags?["Primary"])
        let backdrop = Art(id, .backdrop, dto.backdropImageTags?.first)
            ?? Art(dto.parentBackdropItemID, .backdrop, dto.parentBackdropImageTags?.first)
        if kind == .episode {
            poster = Art(dto.seriesID, .primary, dto.seriesPrimaryImageTag)
            still = own ?? backdrop
        } else {
            poster = own
            still = backdrop ?? Art(id, .thumb, dto.imageTags?["Thumb"])
        }
    }

    /// The name a tile leads with: an episode's show.
    public var title: String { kind == .episode ? seriesName ?? name : name }

    /// The line under it: an episode's number ("S2 E4"), or the year.
    public var detail: String? {
        guard kind == .episode else { return year.map(String.init) }
        guard let episode else { return seriesName == nil ? nil : name }
        return season.map { "S\($0) E\(episode)" } ?? "E\(episode)"
    }
}

enum Checked {
    static func id(_ value: String?) -> String? {
        value.flatMap { $0.wholeMatch(of: /[0-9a-fA-F-]{32,36}/) == nil ? nil : $0 }
    }

    static func tag(_ value: String?) -> String? {
        value.flatMap { $0.wholeMatch(of: /[A-Za-z0-9_-]{1,64}/) == nil ? nil : $0 }
    }

    static func text(_ value: String?, max: Int) -> String? {
        ServerText.nonBlank(value).map { String($0.prefix(max)) }
    }

    static func number(_ value: Int?, in range: ClosedRange<Int>) -> Int? {
        value.flatMap { range.contains($0) ? $0 : nil }
    }
}
