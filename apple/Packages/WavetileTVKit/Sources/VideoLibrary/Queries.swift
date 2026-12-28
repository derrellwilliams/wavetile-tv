import Foundation
import JellyfinKit

/// Every library question the browse screens ask, the same ones `src/api/library.ts` makes. All
/// return checked `VideoItem`s.
public extension LibraryClient {
    private static var shelfLimit: Int { 24 }
    private static var page: Int { 2000 }
    private static var maxPages: Int { 15 }
    /// Lists hold what sorting, filtering and matching need. Overviews stay out: too heavy.
    private static var listFields: [ItemFields] { [.sortName, .genres, .dateCreated, .providerIDs, .originalTitle] }
    private static var shelfFields: [ItemFields] { [.overview, .genres, .providerIDs, .dateCreated] }
    private static var images: [ImageType] { [.primary, .backdrop, .thumb, .logo] }

    /// Movies and episodes stopped partway, latest first.
    func resumable() async throws -> [VideoItem] {
        let params = Paths.GetResumeItemsParameters(
            userID: session.userID, limit: Self.shelfLimit, fields: Self.shelfFields, mediaTypes: [.video],
            imageTypeLimit: 1, enableImageTypes: Self.images
        )
        return Self.items(try await client.send(Paths.getResumeItems(parameters: params)).value.items)
    }

    /// The next episode of each show being watched, without the ones `resumable` already has.
    func nextUp() async throws -> [VideoItem] {
        let params = Paths.GetNextUpParameters(
            userID: session.userID, limit: Self.shelfLimit, fields: Self.shelfFields,
            imageTypeLimit: 1, enableImageTypes: Self.images, enableResumable: false
        )
        return Self.items(try await client.send(Paths.getNextUp(parameters: params)).value.items)
    }

    func recentlyAdded(_ kind: BaseItemKind) async throws -> [VideoItem] {
        let params = Paths.GetLatestMediaParameters(
            userID: session.userID, fields: Self.shelfFields, includeItemTypes: [kind], imageTypeLimit: 1,
            enableImageTypes: Self.images, limit: Self.shelfLimit, isGroupItems: true
        )
        return Self.items(try await client.send(Paths.getLatestMedia(parameters: params)).value)
    }

    /// The whole library of one kind, in pages. Sorting and filtering then happen on the phone.
    func everything(_ kind: BaseItemKind) async throws -> [VideoItem] {
        var all: [VideoItem] = []
        for page in 0..<Self.maxPages {
            var params = query()
            params.includeItemTypes = [kind]
            params.fields = Self.listFields
            params.sortBy = [.sortName]
            params.startIndex = page * Self.page
            params.limit = Self.page
            let raw = try await client.send(Paths.getItems(parameters: params)) { $0.timeoutInterval = 30 }.value.items ?? []
            all += Self.items(raw)
            if raw.count < Self.page { break }
        }
        return Self.unique(all)
    }

    func favorites() async throws -> [VideoItem] {
        var params = query()
        params.includeItemTypes = [.movie, .series]
        params.isFavorite = true
        params.sortBy = [.sortName]
        params.limit = 200
        params.fields = Self.listFields
        return try await items(params)
    }

    func collections() async throws -> [VideoItem] {
        var params = query()
        params.includeItemTypes = [.boxSet]
        params.sortBy = [.sortName]
        params.limit = 200
        return try await items(params)
    }

    /// What a collection holds.
    func children(of parentID: String) async throws -> [VideoItem] {
        var params = query()
        params.isRecursive = nil
        params.parentID = parentID
        params.sortBy = [.premiereDate, .sortName]
        params.limit = 200
        params.fields = Self.listFields
        return try await items(params)
    }

    /// Movies and shows someone is in, newest first.
    func withPerson(_ personID: String) async throws -> [VideoItem] {
        var params = query()
        params.personIDs = [personID]
        params.includeItemTypes = [.movie, .series]
        params.sortBy = [.premiereDate]
        params.sortOrder = [.descending]
        params.limit = 200
        return try await items(params)
    }

    /// One item with everything its page shows.
    func item(_ id: String) async throws -> VideoItem {
        guard let item = VideoItem(try await client.send(Paths.getItem(itemID: id, userID: session.userID)).value) else {
            throw LibraryError.unusable
        }
        return item
    }

    func seasons(of seriesID: String) async throws -> [VideoItem] {
        let params = Paths.GetSeasonsParameters(userID: session.userID, imageTypeLimit: 1, enableImageTypes: Self.images)
        return Self.items(try await client.send(Paths.getSeasons(seriesID: seriesID, parameters: params)).value.items)
    }

    func episodes(of seriesID: String, season seasonID: String) async throws -> [VideoItem] {
        let params = Paths.GetEpisodesParameters(
            userID: session.userID, fields: [.overview], seasonID: seasonID, imageTypeLimit: 1, enableImageTypes: Self.images
        )
        return Self.items(try await client.send(Paths.getEpisodes(seriesID: seriesID, parameters: params)).value.items)
    }

    func similar(to id: String) async throws -> [VideoItem] {
        let params = Paths.GetSimilarItemsParameters(userID: session.userID, limit: 16)
        return Self.items(try await client.send(Paths.getSimilarItems(itemID: id, parameters: params)).value.items)
    }

    struct SearchResults: Sendable {
        public var movies: [VideoItem] = []
        public var shows: [VideoItem] = []
        public var episodes: [VideoItem] = []
        public var people: [Person] = []
        public init() {}
        public var isEmpty: Bool { movies.isEmpty && shows.isEmpty && episodes.isEmpty && people.isEmpty }
    }

    func search(_ term: String) async throws -> SearchResults {
        func find(_ kind: BaseItemKind) async throws -> [VideoItem] {
            var params = query()
            params.searchTerm = term
            params.includeItemTypes = [kind]
            params.limit = Self.shelfLimit
            return try await items(params)
        }
        async let movies = find(.movie)
        async let shows = find(.series)
        async let episodes = find(.episode)
        // People are optional: a server without the endpoint still gets its other results.
        async let people = try? persons(term)
        var results = SearchResults()
        (results.movies, results.shows, results.episodes) = try await (movies, shows, episodes)
        results.people = await people ?? []
        return results
    }

    private func persons(_ term: String) async throws -> [Person] {
        let params = Paths.GetPersonsParameters(limit: Self.shelfLimit, searchTerm: term, userID: session.userID)
        let found = try await client.send(Paths.getPersons(parameters: params)).value.items ?? []
        var seen = Set<String>()
        return found.compactMap { dto in
            guard let id = Checked.id(dto.id), let name = Checked.text(dto.name, max: VideoItem.maxName),
                  seen.insert(id).inserted else { return nil }
            return Person(id: id, name: name, role: "", art: Art(id, .primary, dto.imageTags?["Primary"]))
        }
    }

    func setFavorite(_ id: String, _ on: Bool) async throws {
        let request = on ? Paths.markFavoriteItem(itemID: id, userID: session.userID) : Paths.unmarkFavoriteItem(itemID: id, userID: session.userID)
        _ = try await client.send(request)
    }

    func setPlayed(_ id: String, _ on: Bool) async throws {
        let request = on ? Paths.markPlayedItem(itemID: id, userID: session.userID) : Paths.markUnplayedItem(itemID: id, userID: session.userID)
        _ = try await client.send(request)
    }

    /// Forgets where you were, which takes it off Continue Watching. Watched is left alone.
    func clearProgress(_ id: String) async throws {
        _ = try await client.send(Paths.updateItemUserData(itemID: id, userID: session.userID, UpdateUserItemDataDto(playbackPositionTicks: 0)))
    }

    /// What Play on a show starts: the episode to watch next (one part-watched counts), else the first regular one.
    func episodeToPlay(seriesID: String) async throws -> VideoItem? {
        let params = Paths.GetNextUpParameters(userID: session.userID, limit: 1, seriesID: seriesID, enableResumable: true)
        if let next = Self.items(try await client.send(Paths.getNextUp(parameters: params)).value.items).first { return next }
        return try await allEpisodes(seriesID: seriesID).first
    }

    /// Every regular episode of a show, in order.
    func allEpisodes(seriesID: String) async throws -> [VideoItem] {
        let params = Paths.GetEpisodesParameters(userID: session.userID, fields: [.overview], imageTypeLimit: 1, enableImageTypes: Self.images)
        return Self.items(try await client.send(Paths.getEpisodes(seriesID: seriesID, parameters: params)).value.items)
            .filter { ($0.season ?? 1) > 0 }
    }

    /// The episode after this one in its show, if any.
    func episode(after episode: VideoItem) async throws -> VideoItem? {
        guard let seriesID = episode.seriesID else { return nil }
        let params = Paths.GetEpisodesParameters(userID: session.userID, adjacentTo: episode.id, imageTypeLimit: 1, enableImageTypes: Self.images)
        let around = Self.items(try await client.send(Paths.getEpisodes(seriesID: seriesID, parameters: params)).value.items)
        guard let at = around.firstIndex(where: { $0.id == episode.id }), at + 1 < around.count else { return nil }
        return around[at + 1]
    }

    func artworkURL(_ art: Art?, maxPixelWidth: Int) -> URL? {
        art.flatMap { imageURL(itemID: $0.itemID, kind: $0.kind.rawValue, tag: $0.tag, maxPixelWidth: maxPixelWidth) }
    }

    private func query() -> Paths.GetItemsParameters {
        var params = Paths.GetItemsParameters()
        params.userID = session.userID
        params.isRecursive = true
        params.imageTypeLimit = 1
        params.enableImageTypes = Self.images
        return params
    }

    private func items(_ params: Paths.GetItemsParameters) async throws -> [VideoItem] {
        Self.items(try await client.send(Paths.getItems(parameters: params)).value.items)
    }

    /// Without repeats, which would break a list keyed by ID.
    private static func items(_ dtos: [BaseItemDto]?) -> [VideoItem] {
        unique((dtos ?? []).compactMap(VideoItem.init))
    }

    private static func unique(_ items: [VideoItem]) -> [VideoItem] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }
}

public enum LibraryError: Error {
    /// The server sent something the app can't show.
    case unusable
}
