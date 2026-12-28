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

    @Test func cacheLifetime() {
        let day = 86400000.0
        #expect(LetterboxdStore.Score(rating: nil, at: 0).due(day))
        #expect(!LetterboxdStore.Score(rating: 4, at: 0).due(day))
        #expect(LetterboxdStore.Score(rating: 4, at: 0).due(30 * day))
    }
}
