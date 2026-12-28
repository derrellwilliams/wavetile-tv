import Foundation
import JellyfinKit
import Testing
@testable import VideoLibrary

struct VideoItemTests {
    private static let id = "0123456789abcdef0123456789abcdef"
    private static let showID = "fedcba9876543210fedcba9876543210"

    private func item(_ change: (inout BaseItemDto) -> Void = { _ in }) -> VideoItem? {
        var dto = BaseItemDto()
        dto.id = Self.id
        dto.name = "Sample"
        dto.type = .movie
        change(&dto)
        return VideoItem(dto)
    }

    @Test(arguments: ["", "short", "../../../../etc/passwd/aaaaaaaaaaaaa", "0123456789abcdef0123456789abcde/", "0123456789abcdef0123456789abcdef\n"])
    func anIDThatCouldChangeAURLIsRefused(id: String) {
        #expect(item { $0.id = id } == nil)
    }

    @Test func savedPlaybackMetadataSurvivesRelaunch() throws {
        let movie = try #require(item { dto in
            dto.chapters = [ChapterInfo(name: "Opening", startPositionTicks: 20_000_000)]
        })
        let data = try JSONEncoder().encode(movie)
        var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let track = SubtitleTrack(index: 3, label: "English", language: "eng", isForced: false,
                                  isSDH: false, isExternal: false, isDefault: true, isText: true, isEmbeddedInMP4: true)
        fields["subtitles"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([track, track]))
        let restored = try JSONDecoder().decode(VideoItem.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(restored.chapters == [Chapter(name: "Opening", start: 2)])
        #expect(restored.subtitles == [track])
    }

    @Test func aBlankNameOrAnotherKindIsRefused() {
        #expect(item { $0.name = "  " } == nil)
        #expect(item { $0.type = .audio } == nil)
        #expect(item { $0.type = nil } == nil)
    }

    @Test func numbersOutOfRangeAreDropped() throws {
        let bad = try #require(item {
            $0.productionYear = 99_999
            $0.userData = UserItemDataDto(key: "x", playedPercentage: .infinity)
        })
        #expect(bad.year == nil)
        #expect(bad.progress == nil)
    }

    @Test func anImageTagThatCouldChangeAURLIsDropped() throws {
        #expect(try #require(item { $0.imageTags = ["Primary": "a?b=c&d"] }).poster == nil)
        #expect(try #require(item { $0.imageTags = ["Primary": "abc123"] }).poster?.tag == "abc123")
    }

    @Test func longNamesAreCut() throws {
        #expect(try #require(item { $0.name = String(repeating: "a", count: 5000) }).name.count == 200)
    }

    @Test func anEpisodeLeadsWithItsShow() throws {
        let episode = try #require(item {
            $0.type = .episode
            $0.seriesName = "The Show"
            $0.seriesID = Self.showID
            $0.parentIndexNumber = 2
            $0.indexNumber = 4
            $0.imageTags = ["Primary": "still"]
            $0.seriesPrimaryImageTag = "poster"
        })
        #expect(episode.title == "The Show")
        #expect(episode.detail == "S2 E4 · Sample")
        #expect(episode.still?.itemID == Self.id)
        #expect(episode.poster?.itemID == Self.showID)
    }
}

struct ArrangeTests {
    private func movie(_ n: Int, year: Int? = nil, rating: Float? = nil, played: Bool = false, favorite: Bool = false, genres: [String] = [], certificate: String? = nil) -> VideoItem {
        var dto = BaseItemDto()
        dto.id = String(format: "%032d", n)
        dto.type = .movie
        dto.name = "Movie \(n)"
        dto.productionYear = year
        dto.communityRating = rating
        dto.genres = genres
        dto.officialRating = certificate
        dto.userData = UserItemDataDto(isFavorite: favorite, isPlayed: played, key: "")
        return VideoItem(dto)!
    }

    @Test func missingValuesSortLastAndTiesGoByName() {
        let items = [movie(1, rating: 6), movie(2), movie(3, rating: 8), movie(4, rating: 8)]
        let sorted = LibraryArrangement(sort: .rating).apply(to: items).map(\.name)
        #expect(sorted == ["Movie 3", "Movie 4", "Movie 1", "Movie 2"])
    }

    @Test func filtersCombine() {
        let items = [movie(1, year: 1994, played: true), movie(2, year: 1999), movie(3, year: 2004, favorite: true), movie(4, year: 1991, favorite: true)]
        let shown = LibraryArrangement(decade: 1990, seen: .unwatched, favoritesOnly: true).apply(to: items)
        #expect(shown.map(\.name) == ["Movie 4"])
        #expect(LibraryArrangement.decades(in: items) == [2000, 1990])
        #expect(LibraryArrangement(seen: .unwatched).isFiltered(from: .shows))
    }

    @Test func kidsByRatingGenreOrChoice() {
        let rated = movie(1, certificate: "US:TV-Y7")
        let genre = movie(2, genres: [" Children "])
        let other = movie(3, certificate: "PG-13")
        var rules = KidsRules()
        #expect(rules.isKids(rated) && rules.isKids(genre) && !rules.isKids(other))
        rules.set(other, kids: true)
        rules.set(rated, kids: false)
        #expect(rules.isKids(other) && !rules.isKids(rated))
        // Choosing what the server already says clears the override.
        rules.set(rated, kids: true)
        #expect(rules == { var r = KidsRules(); r.set(other, kids: true); return r }())
    }

    @Test func savedKidsChoicesDropAnythingButIDs() throws {
        let data = Data(#"{"yes":["00000000000000000000000000000001","../etc"],"no":[5]}"#.utf8)
        let rules = try JSONDecoder().decode(KidsRules.self, from: data)
        #expect(rules.yes == ["00000000000000000000000000000001"])
        #expect(rules.no.isEmpty)
    }

    @Test func cacheRoundTripsAndChecksAgain() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let cache = LibraryCache(scope: "server/user", base: base)
        let items = [movie(1, year: 2001, rating: 7), movie(2)]
        cache.write(items, .movies)
        #expect(cache.read(.movies)?.map(\.id) == items.map(\.id))
        #expect(cache.read(.movies)?.first?.year == 2001)
        // A damaged entry is dropped; the rest stays.
        let folder = try #require(FileManager.default.contentsOfDirectory(at: base.appending(path: "Library"), includingPropertiesForKeys: nil).first)
        var json = try #require(String(data: Data(contentsOf: folder.appending(path: "movies.json")), encoding: .utf8))
        json = json.replacingOccurrences(of: "00000000000000000000000000000002", with: "../../x")
        try Data(json.utf8).write(to: folder.appending(path: "movies.json"))
        #expect(cache.read(.movies)?.count == 1)
        cache.clear()
        #expect(cache.read(.movies) == nil)
        #expect(!folder.lastPathComponent.contains("server"))
    }
}
