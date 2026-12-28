import DesignSystem
import Foundation
import JellyfinKit
import Observation
import VideoLibrary

/// The signed-in user's library: the full movie and show lists (from the cache at once, then the
/// server), collections, the Kids choices, and favorite and watched changes made here.
@Observable
final class LibraryStore {
    let letterboxd: LetterboxdStore
    let api: LibraryClient
    let cache: LibraryCache
    /// The account's profile picture; nil without one.
    private(set) var avatarURL: URL?
    /// Nil until the cache or the server has answered.
    private(set) var movies: [VideoItem]?
    private(set) var shows: [VideoItem]?
    private(set) var collections: [VideoItem]?
    /// The last refresh failed; what's shown is from the cache.
    private(set) var refreshFailed = false
    var kids: KidsRules {
        didSet { save(kids, key: kidsKey) }
    }

    /// Favorite and watched changes made here, newer than the lists: applied over any copy of an item.
    private var marks: [String: Mark] = [:]
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private let kidsKey: String
    #if DEBUG
    @ObservationIgnored private(set) var isSample = false
    #endif

    struct Mark {
        var favorite: Bool?
        var played: Bool?
        var clearedProgress = false
        /// Where playback here stopped: fraction and seconds.
        var progress: (Double, Int)?
        let at = Date()
    }

    init(session: ServerSession, token: String, auth: AuthService) {
        api = LibraryClient(session: session, token: token, auth: auth)
        let scope = "\(session.serverID)/\(session.userID)"
        letterboxd = LetterboxdStore(api: api, scope: scope)
        cache = LibraryCache(scope: scope)
        kidsKey = "kids.\(session.serverID).\(session.userID)"
        kids = UserDefaults.standard.data(forKey: kidsKey).flatMap { try? JSONDecoder().decode(KidsRules.self, from: $0) } ?? KidsRules()
        movies = cache.read(.movies)
        shows = cache.read(.shows)
        collections = cache.read(.collections)
    }

    /// At launch and on return to the app. A failed check (offline) keeps the last picture.
    func loadAccount() async {
        #if DEBUG
        if isSample { return }
        #endif
        guard let url = try? await api.avatarURL() else { return }
        avatarURL = url
    }

    /// `maxPixelWidth` should be about the drawn width × the screen's scale.
    func artwork(_ art: Art?, maxPixelWidth: Int) -> ArtworkSource {
        #if DEBUG
        if isSample { return .placeholder(seed: abs((art?.itemID ?? "").hashValue % 97)) }
        #endif
        return .url(api.artworkURL(art, maxPixelWidth: maxPixelWidth))
    }

    // MARK: Lists

    /// The full movie, show and collection lists. Callers share a refresh in flight.
    func refresh() async {
        if let refreshing { return await refreshing.value }
        let task = Task { await fetchAll() }
        refreshing = task
        await task.value
        refreshing = nil
    }

    private func fetchAll() async {
        #if DEBUG
        if isSample { return }
        #endif
        let started = Date()
        async let movies = api.everything(.movie)
        async let shows = api.everything(.series)
        async let collections = try? api.collections()
        do {
            let (movies, shows) = try await (movies, shows)
            self.movies = movies
            letterboxd.update(movies)
            self.shows = shows
            cache.write(movies, .movies)
            cache.write(shows, .shows)
            if let collections = await collections {
                self.collections = collections
                cache.write(collections, .collections)
            }
            // The lists now hold what the server was told before this refresh began.
            marks = marks.filter { $0.value.at > started }
            refreshFailed = false
        } catch {
            Log.library.error("Library didn't load: \(Log.publicText(error), privacy: .public)")
            refreshFailed = true
        }
    }

    /// Kids' shows' IDs, once the show list is here.
    var kidsShowIDs: Set<String>? {
        shows.map(kids.kidsShowIDs)
    }

    /// Items without kids' things: an episode is told apart through its show.
    func withoutKids(_ items: [VideoItem]) -> [VideoItem] {
        let ids = kidsShowIDs ?? []
        return items.filter { !kids.contains($0, kidsShowIDs: ids) }
    }

    func onlyKids(_ items: [VideoItem]) -> [VideoItem] {
        let ids = kidsShowIDs ?? []
        return items.filter { kids.contains($0, kidsShowIDs: ids) }
    }

    // MARK: Marks

    /// The item with any change made here since it was fetched.
    func current(_ item: VideoItem) -> VideoItem {
        guard let mark = marks[item.id] else { return item }
        var item = item
        if let favorite = mark.favorite { item.isFavorite = favorite }
        if let played = mark.played {
            item.isPlayed = played
            item.progress = nil
            item.resumeSeconds = nil
        }
        if mark.clearedProgress {
            item.progress = nil
            item.resumeSeconds = nil
        }
        if let (fraction, seconds) = mark.progress {
            item.progress = fraction
            item.resumeSeconds = seconds
            item.isPlayed = false
        }
        return item
    }

    func current(_ items: [VideoItem]) -> [VideoItem] {
        marks.isEmpty ? items : items.map(current)
    }

    /// Whether an item was taken off Continue Watching here.
    func isDismissed(_ item: VideoItem) -> Bool {
        marks[item.id]?.clearedProgress == true || marks[item.id]?.played == true
    }

    /// Shown at once; put back if the server says no.
    func setFavorite(_ item: VideoItem, _ on: Bool) async throws {
        try await mark(item.id, { $0.favorite = on }) { try await self.api.setFavorite(item.id, on) }
    }

    func setPlayed(_ item: VideoItem, _ on: Bool) async throws {
        try await mark(item.id, { $0.played = on }) { try await self.api.setPlayed(item.id, on) }
    }

    func clearProgress(_ item: VideoItem) async throws {
        try await mark(item.id, { $0.clearedProgress = true }) { try await self.api.clearProgress(item.id) }
    }

    /// After playback: where it stopped, so shelves and buttons show it before the next refresh.
    /// Past 90% counts as watched, as the server does.
    func recordProgress(_ item: VideoItem, seconds: Double, duration: Double?) {
        guard let duration, duration > 0, seconds.isFinite, seconds > 30 else { return }
        var mark = Mark(favorite: marks[item.id]?.favorite)
        let fraction = seconds / duration
        if fraction >= 0.9 { mark.played = true } else { mark.progress = (fraction, Int(seconds)) }
        marks[item.id] = mark
    }

    private func mark(_ id: String, _ change: (inout Mark) -> Void, send: () async throws -> Void) async throws {
        let before = marks[id]
        var mark = Mark(favorite: before?.favorite, played: before?.played, clearedProgress: before?.clearedProgress ?? false)
        change(&mark)
        marks[id] = mark
        #if DEBUG
        if isSample { return }
        #endif
        do {
            try await send()
        } catch {
            marks[id] = before
            throw error
        }
    }

    private func save(_ value: some Encodable, key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    #if DEBUG
    /// Stands in for the server in previews and with `-sampleLibrary`.
    func useSample() {
        isSample = true
        movies = Sample.items(.movie, "Sample Movie", 200, count: 30)
        shows = Sample.items(.series, "Sample Show", 300, count: 16)
        collections = Sample.items(.boxSet, "Sample Collection", 400, count: 4)
    }
    #endif
}

#if DEBUG
/// A made-up library: no server, no real titles.
enum Sample {
    static func items(_ kind: BaseItemKind, _ name: String, _ first: Int, count: Int = 8) -> [VideoItem] {
        (0..<count).compactMap { index in
            var dto = BaseItemDto()
            dto.id = String(format: "%032d", first + index)
            dto.type = kind
            dto.name = "\(name) \(index + 1)"
            dto.productionYear = 2026 - index * 3
            dto.communityRating = Float(9 - Double(index % 7) * 0.7)
            dto.runTimeTicks = (80 + index * 7) * 600_000_000
            dto.officialRating = index % 5 == 0 ? "TV-Y7" : "PG-13"
            dto.overview = "A made-up \(kind == .series ? "show" : "film") for looking at the layout. Nothing here comes from a real library."
            dto.dateCreated = Date(timeIntervalSince1970: 1_790_000_000 - Double(index) * 86_400)
            dto.imageTags = ["Primary": "sample\(index)"]
            dto.backdropImageTags = ["backdrop\(index)"]
            dto.genres = index % 5 == 0 ? ["Children"] : ["Drama"]
            if kind == .episode {
                dto.seriesID = String(format: "%032d", 300 + index)
                dto.seriesName = "Sample Show \(index + 1)"
                dto.seriesPrimaryImageTag = "sample\(index)"
                dto.parentIndexNumber = 1
                dto.indexNumber = index + 1
                dto.userData = UserItemDataDto(key: "", playedPercentage: Double(80 - index * 10))
            }
            if kind == .series { dto.userData = UserItemDataDto(key: "", unplayedItemCount: index + 1) }
            return VideoItem(dto)
        }
    }
}
#endif
