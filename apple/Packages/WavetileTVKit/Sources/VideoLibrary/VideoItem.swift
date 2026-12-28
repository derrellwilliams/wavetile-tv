import Foundation
import JellyfinKit

/// One image on the server: which item holds it, which kind, and the tag that names its version.
public struct Art: Hashable, Sendable, Codable {
    public enum Kind: String, Sendable, Codable { case primary = "Primary", backdrop = "Backdrop", thumb = "Thumb", logo = "Logo" }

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

    /// Read back from the cache: checked again, since the file could be anything.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let art = Art(
            try container.decode(String.self, forKey: .itemID),
            try container.decode(Kind.self, forKey: .kind),
            try container.decode(String.self, forKey: .tag)
        ) else { throw DecodingError.dataCorruptedError(forKey: .tag, in: container, debugDescription: "bad art") }
        self = art
    }
}

/// Someone in the cast or crew.
public struct Person: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let name: String
    /// The character, or the job for crew ("Director"); empty for a plain actor.
    public let role: String
    public let art: Art?

    public init(id: String, name: String, role: String, art: Art?) {
        self.id = id
        self.name = name
        self.role = role
        self.art = art
    }
}

/// What the app keeps of a Jellyfin item. Everything the server sends is checked here, once, with
/// the same rules as `src/api/items.ts`: IDs and image tags go into URLs, so they must look like
/// IDs; text is cut to a sane length; numbers are range-checked. Nothing else in the app reads a
/// `BaseItemDto`.
public struct VideoItem: Identifiable, Hashable, Sendable, Codable {
    public enum Kind: String, Sendable, Codable { case movie, series, season, episode, collection }

    public let id: String
    public let kind: Kind
    public let name: String
    /// Lowercased, for sorting.
    public let originalTitle: String?
    public let sortName: String
    public let year: Int?
    public let endYear: Int?
    /// Series only: still running.
    public let continuing: Bool
    public let minutes: Int?
    /// Community rating, 0 to 10.
    public let rating: Double?
    public let certificate: String?
    public let overview: String?
    public let genres: [String]
    /// When it was added to the library.
    public let added: Date?
    public var isPlayed: Bool
    public var isFavorite: Bool
    /// How far through, 0 to 1, when partly watched.
    public var progress: Double?
    /// Where to resume, in seconds, when partly watched.
    public var resumeSeconds: Int?
    /// Series and seasons: episodes not yet watched.
    public let unplayed: Int?
    public let seriesID: String?
    public let seriesName: String?
    public let seasonID: String?
    public let season: Int?
    public let episode: Int?
    public let tmdb: String?
    /// Portrait art; an episode has its show's.
    public let poster: Art?
    /// Landscape art: an episode's own still, or a thumb or backdrop.
    public let still: Art?
    public let backdrop: Art?
    public let logo: Art?
    /// Detail pages only.
    public let people: [Person]
    /// The whole length in Jellyfin ticks (100 ns), for reporting playback.
    public let runTimeTicks: Int?
    /// The subtitle tracks of its first version (detail pages only).
    public let subtitles: [SubtitleTrack]
    /// How many versions the server has (more than one shows a picker).
    public let versionCount: Int
    /// Chapter marks, in order (detail pages only).
    public let chapters: [Chapter]
    /// Scrub thumbnail layout for each version ID, the size nearest 320 wide (detail pages only).
    public let trickplay: [String: TrickInfo]

    static let maxName = 200, maxOverview = 2000, maxList = 40

    public init?(_ dto: BaseItemDto) {
        guard let id = Checked.id(dto.id), let name = Checked.text(dto.name, max: Self.maxName) else { return nil }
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
        originalTitle = Checked.text(dto.originalTitle, max: Self.maxName)
        sortName = (Checked.text(dto.sortName, max: Self.maxName) ?? name).lowercased()
        year = Checked.number(dto.productionYear, in: 1870...2200)
        endYear = dto.endDate.map { Calendar(identifier: .gregorian).component(.year, from: $0) }
            .flatMap { Checked.number($0, in: 1870...2200) }
        continuing = kind == .series && dto.status == "Continuing"
        let ticks = Checked.number(dto.runTimeTicks, in: 1...1_000_000_000_000_000)
        runTimeTicks = ticks
        minutes = ticks.map { max(1, Int((Double($0) / 600_000_000).rounded())) }
        rating = Checked.decimal(dto.communityRating.map(Double.init), in: 0...10)
        certificate = Checked.text(dto.officialRating, max: 20)
        overview = Checked.text(dto.overview, max: Self.maxOverview)
        genres = Array((dto.genres ?? []).compactMap { Checked.text($0, max: 60) }.prefix(Self.maxList))
        added = dto.dateCreated
        season = Checked.number(dto.parentIndexNumber, in: 0...10_000)
        episode = Checked.number(dto.indexNumber, in: 0...100_000)
        seriesID = Checked.id(dto.seriesID)
        seriesName = Checked.text(dto.seriesName, max: Self.maxName)
        seasonID = Checked.id(dto.seasonID)
        isPlayed = dto.userData?.isPlayed ?? false
        isFavorite = dto.userData?.isFavorite ?? false
        unplayed = Checked.number(dto.userData?.unplayedItemCount, in: 1...100_000)
        let position = Checked.number(dto.userData?.playbackPositionTicks, in: 1...1_000_000_000_000_000)
        let percent = Checked.decimal(dto.userData?.playedPercentage, in: 0...100)
        let fraction = percent.map { $0 / 100 } ?? {
            guard let ticks, let position else { return nil }
            return min(1, Double(position) / Double(ticks))
        }()
        let partway = fraction.flatMap { $0 > 0 && $0 < 1 ? $0 : nil }
        progress = partway
        resumeSeconds = partway == nil ? nil : position.map { Int((Double($0) / 10_000_000).rounded()) }
        let tmdb = dto.providerIDs?["Tmdb"] ?? dto.providerIDs?.first { $0.key.lowercased() == "tmdb" }?.value
        self.tmdb = tmdb.flatMap { $0.wholeMatch(of: /[1-9][0-9]{0,8}/) == nil ? nil : $0 }

        let own = Art(id, .primary, dto.imageTags?["Primary"])
        let backdrop = Art(id, .backdrop, dto.backdropImageTags?.first)
            ?? Art(dto.parentBackdropItemID, .backdrop, dto.parentBackdropImageTags?.first)
        self.backdrop = backdrop
        logo = Art(id, .logo, dto.imageTags?["Logo"]) ?? Art(dto.parentLogoItemID, .logo, dto.parentLogoImageTag)
        if kind == .episode {
            poster = Art(dto.seriesID, .primary, dto.seriesPrimaryImageTag)
            still = own ?? backdrop
        } else {
            poster = own
            still = Art(id, .thumb, dto.imageTags?["Thumb"]) ?? backdrop ?? Art(dto.parentThumbItemID, .thumb, dto.parentThumbImageTag)
        }

        var people: [Person] = []
        for entry in (dto.people ?? []).prefix(Self.maxList) {
            guard let personID = Checked.id(entry.id), let personName = Checked.text(entry.name, max: Self.maxName),
                  !people.contains(where: { $0.id == personID }) else { continue }
            let job = entry.type.map(\.rawValue).flatMap { $0 == "Actor" ? nil : String($0.prefix(40)) } ?? ""
            people.append(Person(id: personID, name: personName, role: Checked.text(entry.role, max: Self.maxName) ?? job,
                                 art: Art(personID, .primary, entry.primaryImageTag)))
        }
        self.people = people
        subtitles = SubtitleTrack.from(dto.mediaSources?.first?.mediaStreams ?? [])
        versionCount = min(dto.mediaSources?.count ?? 0, 20)
        chapters = Chapter.from(dto.chapters ?? [])
        var tricks: [String: TrickInfo] = [:]
        for (version, sizes) in (dto.trickplay ?? [:]).prefix(Self.maxList) {
            guard let version = Checked.id(version) else { continue }
            let checked = sizes.values.prefix(10).compactMap {
                TrickInfo(width: $0.width, height: $0.height, tileWidth: $0.tileWidth, tileHeight: $0.tileHeight,
                          count: $0.thumbnailCount, interval: $0.interval)
            }
            if let best = TrickInfo.pick(checked, wanted: 320) { tricks[version] = best }
        }
        trickplay = tricks
    }

    /// The name a tile leads with: an episode's show.
    public var title: String { kind == .episode ? seriesName ?? name : name }

    /// The line under a tile: an episode's number and name, a show's count to watch, or the years.
    public var detail: String? {
        switch kind {
        case .episode:
            guard let code = episodeCode else { return seriesName == nil ? nil : name }
            return seriesName == nil ? code : "\(code) · \(name)"
        case .series where unplayed != nil:
            return "\(unplayed!) to watch"
        default:
            return years
        }
    }

    /// "S2 E5", "E5", or nil without numbers.
    public var episodeCode: String? {
        let parts = [season.map { "S\($0)" }, episode.map { "E\($0)" }].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// "2019", "2019 – 2023", "2019 – now".
    public var years: String? {
        guard let year else { return nil }
        guard kind == .series else { return String(year) }
        if continuing { return "\(year) – now" }
        if let endYear, endYear != year { return "\(year) – \(endYear)" }
        return String(year)
    }

    /// The mono line of facts under a title: episode, years, runtime, certificate, rating.
    public var facts: [String] {
        var list: [String] = []
        if kind == .episode, let episodeCode { list.append(episodeCode) }
        if let years { list.append(years) }
        if let minutes, kind != .series { list.append(Self.runtime(minutes)) }
        if let certificate { list.append(certificate) }
        if let rating, rating > 0 { list.append(String(format: "%.1f/10", rating)) }
        return list
    }

    /// "2h 12m", "48m".
    public static func runtime(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest)m" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }

    /// Something that can be played straight away.
    public var isPlayable: Bool { kind == .movie || kind == .episode }

    /// Read back from the cache: the strings that go into URLs are checked again.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = Checked.id(try c.decode(String.self, forKey: .id)) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "bad id")
        }
        self.id = id
        kind = try c.decode(Kind.self, forKey: .kind)
        name = String(try c.decode(String.self, forKey: .name).prefix(Self.maxName))
        originalTitle = Checked.text(try c.decodeIfPresent(String.self, forKey: .originalTitle), max: Self.maxName)
        sortName = String(try c.decode(String.self, forKey: .sortName).prefix(Self.maxName))
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        endYear = try c.decodeIfPresent(Int.self, forKey: .endYear)
        continuing = try c.decode(Bool.self, forKey: .continuing)
        minutes = try c.decodeIfPresent(Int.self, forKey: .minutes)
        rating = try c.decodeIfPresent(Double.self, forKey: .rating)
        certificate = try c.decodeIfPresent(String.self, forKey: .certificate)
        overview = try c.decodeIfPresent(String.self, forKey: .overview)
        genres = try c.decode([String].self, forKey: .genres)
        added = try c.decodeIfPresent(Date.self, forKey: .added)
        isPlayed = try c.decode(Bool.self, forKey: .isPlayed)
        isFavorite = try c.decode(Bool.self, forKey: .isFavorite)
        progress = try c.decodeIfPresent(Double.self, forKey: .progress)
        resumeSeconds = try c.decodeIfPresent(Int.self, forKey: .resumeSeconds)
        unplayed = try c.decodeIfPresent(Int.self, forKey: .unplayed)
        seriesID = Checked.id(try c.decodeIfPresent(String.self, forKey: .seriesID))
        seriesName = try c.decodeIfPresent(String.self, forKey: .seriesName)
        seasonID = Checked.id(try c.decodeIfPresent(String.self, forKey: .seasonID))
        season = try c.decodeIfPresent(Int.self, forKey: .season)
        episode = try c.decodeIfPresent(Int.self, forKey: .episode)
        tmdb = try c.decodeIfPresent(String.self, forKey: .tmdb).flatMap { $0.wholeMatch(of: /[1-9][0-9]{0,8}/) == nil ? nil : $0 }
        poster = try? c.decodeIfPresent(Art.self, forKey: .poster)
        still = try? c.decodeIfPresent(Art.self, forKey: .still)
        backdrop = try? c.decodeIfPresent(Art.self, forKey: .backdrop)
        logo = try? c.decodeIfPresent(Art.self, forKey: .logo)
        people = []
        runTimeTicks = try c.decodeIfPresent(Int.self, forKey: .runTimeTicks)
        // Downloads retain these after relaunch, including with no server.
        var indexes = Set<Int>()
        subtitles = (try c.decodeIfPresent([SubtitleTrack].self, forKey: .subtitles) ?? []).prefix(100).filter {
            (0...1000).contains($0.index) && $0.label.count <= 200 && ($0.language?.count ?? 0) <= 12
                && indexes.insert($0.index).inserted
        }
        versionCount = 0
        trickplay = [:]
        var starts = Set<Double>()
        chapters = (try c.decodeIfPresent([Chapter].self, forKey: .chapters) ?? []).prefix(200).filter {
            (0...100_000_000).contains($0.start) && $0.name.count <= 80 && starts.insert($0.start).inserted
        }.sorted { $0.start < $1.start }
    }
}

/// A chapter mark: where it starts and what it's called.
public struct Chapter: Hashable, Sendable, Codable {
    public let name: String
    public let start: Double

    public init(name: String, start: Double) {
        self.name = name
        self.start = start
    }

    /// Checked and sorted; at most 200. An unnamed one is "Chapter N".
    static func from(_ infos: [ChapterInfo]) -> [Chapter] {
        var chapters: [Chapter] = []
        var seen = Set<Int>()
        for info in infos.prefix(200) {
            guard let ticks = info.startPositionTicks, (0...1_000_000_000_000_000).contains(ticks), seen.insert(ticks).inserted else { continue }
            chapters.append(Chapter(name: Checked.text(info.name, max: 80) ?? "Chapter \(chapters.count + 1)", start: Double(ticks) / 10_000_000))
        }
        return chapters.sorted { $0.start < $1.start }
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

    static func decimal(_ value: Double?, in range: ClosedRange<Double>) -> Double? {
        value.flatMap { $0.isFinite && range.contains($0) ? $0 : nil }
    }
}
