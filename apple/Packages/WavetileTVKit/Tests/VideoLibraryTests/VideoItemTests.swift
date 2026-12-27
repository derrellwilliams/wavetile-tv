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
        #expect(episode.detail == "S2 E4")
        #expect(episode.still?.itemID == Self.id)
        #expect(episode.poster?.itemID == Self.showID)
    }
}
