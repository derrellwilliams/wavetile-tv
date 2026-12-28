import Foundation
import JellyfinKit
import Testing
import VideoLibrary
@testable import Features

@MainActor struct LetterboxdTests {
    @Test func ratingsCSV() throws {
        var dto = BaseItemDto()
        dto.id = String(repeating: "a", count: 32)
        dto.name = "The Amélie, Part One"
        dto.type = .movie
        dto.productionYear = 2001
        dto.providerIDs = ["Tmdb": "42"]
        let movie = try #require(VideoItem(dto))
        let csv = "\u{feff}Name,Year,Rating\r\n\"Amelie, Part One\",2000,4.5"
        #expect(try LetterboxdImport.match(csv, movies: [movie]) == ["42": 4.5])
        #expect(try LetterboxdImport.match(csv + "\n\"Amelie, Part One\",1980,3\n", movies: [movie]).isEmpty)
    }

    @Test func nearYearNeverTakesAClaimedFilm() throws {
        func movie(_ letter: Character, _ name: String, _ year: Int, _ tmdb: String) throws -> VideoItem {
            var dto = BaseItemDto()
            dto.id = String(repeating: letter, count: 32)
            dto.name = name
            dto.type = .movie
            dto.productionYear = year
            dto.providerIDs = ["Tmdb": tmdb]
            return try #require(VideoItem(dto))
        }
        let movies = [try movie("a", "Night", 2000, "1"), try movie("b", "Night", 2001, "2"),
                      try movie("c", "Day", 2000, "3"), try movie("d", "Day", 2002, "4")]
        let csv = "Name,Year,Rating\nNight,2000,4\nDay,2001,3"
        #expect(try LetterboxdImport.match(csv, movies: movies) == ["1": 4])
    }

    @Test func zippedExportAndAlternateTitle() async throws {
        // Synthetic compressed ratings.csv with one row (Original, 2000, 3.5).
        let data = try #require(Data(base64Encoded: "UEsDBBQAAAAIAM9DnF0eb+q2JQAAACMAAAALAAAAcmF0aW5ncy5jc3bzS8xN1YlMTSzSCUosycxL5/IvykzPzEvM0TEyMDDQMdYz5QIAUEsBAhQDFAAAAAgAz0OcXR5v6rYlAAAAIwAAAAsAAAAAAAAAAAAAAIABAAAAAHJhdGluZ3MuY3N2UEsFBgAAAAABAAEAOQAAAE4AAAAAAA=="))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        var dto = BaseItemDto()
        dto.id = String(repeating: "b", count: 32)
        dto.name = "Local title"
        dto.originalTitle = "Original"
        dto.productionYear = 2000
        dto.type = .movie
        dto.providerIDs = ["TMDB": "42"]
        let movie = try #require(VideoItem(dto))
        let result = try await LetterboxdImport.load(url, movies: [movie])
        #expect(result == ["42": 3.5])
    }

    @Test func checkedScores() {
        #expect(LetterboxdStore.personal(#"{"42":4.5,"3":0,"4":3.1,"xyz":4}"#) == ["42": 4.5])
        #expect(LetterboxdClient.rating(#"{"ratingValue":"3.87"}"#) == 3.87)
        #expect(LetterboxdClient.rating(#"{"ratingValue":6}"#) == nil)
    }

    @Test func newestRatingWins() {
        let entry = "<item><tmdb:movieId>42</tmdb:movieId><letterboxd:memberRating>"
        let end = "</letterboxd:memberRating></item>"
        #expect(LetterboxdClient.recent(entry + "4.5" + end + entry + "2" + end) == ["42": 4.5])
        #expect(LetterboxdClient.recent(entry + "5.5" + end).isEmpty)
    }

    @Test func watchHistory() throws {
        var history = LetterboxdHistory(watched: ["42": "2024-02-29"], watchlist: ["42", "9"])
        func entry(_ id: String, _ date: String) -> String {
            "<item><tmdb:movieId>\(id)</tmdb:movieId><letterboxd:watchedDate>\(date)</letterboxd:watchedDate></item>"
        }
        history.refresh(entry("42", "2025-01-01") + entry("42", "2024-10-01") + entry("9", "2025-02-29") + entry("3", "2026-01-01"), library: ["42", "9"])
        #expect(history.watched == ["42": "2025-01-01"])
        #expect(history.watchlist == ["9"])
        #expect(LetterboxdHistory.checked(try JSONEncoder().encode(history)) == history)
        history.watchlist.insert("../9")
        #expect(LetterboxdHistory.checked(try JSONEncoder().encode(history)) == nil)
    }

    @Test func rewatchAndLibraryFilters() throws {
        var dto = BaseItemDto()
        dto.type = .movie
        dto.productionYear = 2000
        dto.name = "Original"
        dto.id = String(repeating: "b", count: 32)
        dto.providerIDs = ["TMDB": "42"]
        let first = try #require(VideoItem(dto))
        dto.name = "Another"
        dto.id = String(repeating: "a", count: 32)
        dto.providerIDs = ["TMDB": "9"]
        let items = [try #require(VideoItem(dto)), first]
        let csv = "Name,Year,Watched Date\nOriginal,2000,2024-02-29\nOriginal,2000,2022-01-01"
        let dates = try LetterboxdImport.rows(csv, movies: items, field: "Watched Date")
        #expect(dates == ["42": "2024-02-29"])
        #expect(LibraryArrangement.movies.apply(to: items, watched: Set(dates.keys)).compactMap(\.tmdb) == ["9"])
        #expect(LibraryArrangement(seen: .watchlist).apply(to: items, watchlist: ["9"]).compactMap(\.tmdb) == ["9"])
        #expect(LibraryArrangement(sort: .personal).apply(to: items, values: ["42": 4]).compactMap(\.tmdb) == ["42", "9"])
    }

    @Test func privateErrorsStayOutOfLogs() {
        let error = NSError(domain: "private-server", code: 403, userInfo: [NSLocalizedDescriptionKey: "token"])
        #expect(!Log.publicText(error).contains("private-server"))
        #expect(!Log.publicText(error).contains("token"))
    }

    @Test func cacheLifetime() {
        let day = 86400000.0
        #expect(LetterboxdStore.Score(rating: nil, at: 0).due(day))
        #expect(!LetterboxdStore.Score(rating: 4, at: 0).due(day))
        #expect(LetterboxdStore.Score(rating: 4, at: 0).due(30 * day))
    }
}
