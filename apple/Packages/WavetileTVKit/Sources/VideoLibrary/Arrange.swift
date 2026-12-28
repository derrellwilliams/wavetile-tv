import Foundation

/// Sorting and filtering a library on the phone (`src/features/library/arrange.ts`). The whole
/// list is already in memory, so changing the order or a filter never waits for the server.
public struct LibraryArrangement: Hashable, Sendable, Codable {
    public enum Sort: String, CaseIterable, Sendable, Codable {
        case name, added, year, rating, runtime, letterboxd, personal, watchedDate

        public var title: String {
            switch self {
            case .name: "Name"
            case .added: "Date Added"
            case .year: "Year"
            case .rating: "Rating"
            case .runtime: "Runtime"
            case .letterboxd: "Letterboxd Rating"
            case .personal: "My Rating"
            case .watchedDate: "Last Watched"
            }
        }
    }

    public enum Seen: String, CaseIterable, Sendable, Codable {
        case any, watched, unwatched, watchlist

        public var title: String {
            switch self {
            case .any: "All"
            case .watched: "Watched"
            case .unwatched: "Unwatched"
            case .watchlist: "Letterboxd Watchlist"
            }
        }
    }

    public var sort: Sort = .name
    /// First year of the decade (1990), or nil for any.
    public var decade: Int?
    public var seen: Seen = .any
    public var favoritesOnly = false

    public init(sort: Sort = .name, decade: Int? = nil, seen: Seen = .any, favoritesOnly: Bool = false) {
        self.sort = sort
        self.decade = decade
        self.seen = seen
        self.favoritesOnly = favoritesOnly
    }

    public static let movies = LibraryArrangement(sort: .added, seen: .unwatched)
    public static let shows = LibraryArrangement(sort: .name)

    /// Whether a filter differs from `base`, so Clear Filters has something to undo.
    public func isFiltered(from base: LibraryArrangement) -> Bool {
        decade != base.decade || seen != base.seen || favoritesOnly != base.favoritesOnly
    }

    /// The items to show, in order. Items missing the sorted value go last; ties go by name.
    public func apply(to items: [VideoItem], watched: Set<String> = [], watchlist: Set<String> = [], values: [String: Double] = [:]) -> [VideoItem] {
        let shown = items.filter { item in
            let id = item.kind == .movie ? item.tmdb ?? "" : ""
            let played = item.isPlayed || watched.contains(id)
            return (decade == nil || item.year.map { $0 / 10 * 10 } == decade)
                && (seen == .watchlist ? watchlist.contains(id) : seen == .any || played == (seen == .watched))
                && (!favoritesOnly || item.isFavorite)
        }
        guard let value = Self.value(sort, values: values) else { return shown.sorted(by: Self.byName) }
        let descending = sort != .runtime
        return shown.sorted { a, b in
            switch (value(a), value(b)) {
            case let (x?, y?) where x != y: descending ? x > y : x < y
            case (nil, _?): false
            case (_?, nil): true
            default: Self.byName(a, b)
            }
        }
    }

    /// Every decade in the list, newest first.
    public static func decades(in items: [VideoItem]) -> [Int] {
        Set(items.compactMap { $0.year.map { $0 / 10 * 10 } }).sorted(by: >)
    }

    private static func value(_ sort: Sort, values: [String: Double]) -> ((VideoItem) -> Double?)? {
        switch sort {
        case .letterboxd, .personal, .watchedDate: { values[$0.tmdb ?? ""] }
        case .name: nil
        case .added: { $0.added?.timeIntervalSince1970 }
        case .year: { $0.year.map(Double.init) }
        case .rating: { $0.rating }
        case .runtime: { $0.minutes.map(Double.init) }
        }
    }

    private static func byName(_ a: VideoItem, _ b: VideoItem) -> Bool {
        // Numbers in names count as numbers: Part 2 before Part 10.
        switch a.sortName.localizedStandardCompare(b.sortName) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: a.id < b.id
        }
    }
}

/// Which shows are kids' shows (`src/features/kids/kids.ts`): a children's rating (TV-Y, TV-Y7)
/// or the Children / Kids genre, unless overruled for one show from its page.
public struct KidsRules: Hashable, Sendable, Codable {
    /// Shows put in Kids by hand.
    public private(set) var yes: Set<String> = []
    /// Shows kept out of Kids by hand.
    public private(set) var no: Set<String> = []

    public init() {}

    private static let strictCertificates: Set<String> = ["TV-Y", "TV-Y7", "TV-Y7-FV"]
    private static let strictGenres: Set<String> = ["children", "kids"]
    static let maxIDs = 1000

    /// What the server says about a show, ignoring any choice made here.
    public static func looksKids(_ item: VideoItem) -> Bool {
        var certificate = (item.certificate ?? "").trimmingCharacters(in: .whitespaces).uppercased()
        if let range = certificate.firstMatch(of: /^[A-Z]{2}:/)?.range { certificate.removeSubrange(range) }
        return strictCertificates.contains(certificate)
            || item.genres.contains { strictGenres.contains($0.trimmingCharacters(in: .whitespaces).lowercased()) }
    }

    public func isKids(_ show: VideoItem) -> Bool {
        if no.contains(show.id) { return false }
        if yes.contains(show.id) { return true }
        return Self.looksKids(show)
    }

    /// Puts a show in Kids or out of it. Choosing what the server's data already says clears the override.
    public mutating func set(_ show: VideoItem, kids: Bool) {
        yes.remove(show.id)
        no.remove(show.id)
        guard kids != Self.looksKids(show) else { return }
        if kids { if yes.count < Self.maxIDs { yes.insert(show.id) } } else if no.count < Self.maxIDs { no.insert(show.id) }
    }

    /// Whether an item belongs in Kids: a show (or movie) on its own data, an episode or season through its show.
    public func contains(_ item: VideoItem, kidsShowIDs: Set<String>) -> Bool {
        switch item.kind {
        case .series, .movie: isKids(item)
        default: item.seriesID.map(kidsShowIDs.contains) ?? false
        }
    }

    public func kidsShowIDs(_ shows: [VideoItem]) -> Set<String> {
        Set(shows.filter(isKids).map(\.id))
    }

    /// Saved choices read back: anything that isn't an ID is dropped.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func ids(_ key: CodingKeys) -> Set<String> {
            Set(((try? c.decode([String].self, forKey: key)) ?? []).compactMap(Checked.id).prefix(Self.maxIDs))
        }
        yes = ids(.yes)
        no = ids(.no)
    }
}

/// What Home's movie shelves hold, worked out from the cached library (`src/features/home/shelves.ts`).
public enum HomeShelves {
    public static let count = 24

    /// Movies not watched yet, best rated first, then newest. Children's movies are left out.
    public static func unwatchedMovies(_ library: [VideoItem], count: Int = count) -> [VideoItem] {
        Array(library.filter { !$0.isPlayed && !KidsRules.looksKids($0) }.sorted { a, b in
            switch (a.rating, b.rating) {
            case let (x?, y?) where x != y: x > y
            case (nil, _?): false
            case (_?, nil): true
            default: (a.added ?? .distantPast) > (b.added ?? .distantPast)
            }
        }.prefix(count))
    }

    /// Home's spotlight: unwatched movies with a backdrop and the best ratings, children's left out.
    public static func spotlight(_ library: [VideoItem], count: Int = 8) -> [VideoItem] {
        Array(unwatchedMovies(library, count: .max).filter { $0.backdrop != nil && $0.rating != nil }.prefix(count))
    }

    /// What was stopped partway first, then next episodes; each show once.
    public static func upNext(_ resumable: [VideoItem], _ nextUp: [VideoItem]) -> [VideoItem] {
        var seen = Set<String>()
        return (resumable + nextUp).filter { seen.insert($0.seriesID ?? $0.id).inserted }
    }
}
