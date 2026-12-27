import JellyfinKit
import Testing
import VideoLibrary
@testable import Features

@MainActor struct HomeModelTests {
    private func episode(_ digit: Character, show: Character) throws -> VideoItem {
        var dto = BaseItemDto()
        dto.id = String(repeating: digit, count: 32)
        dto.seriesID = String(repeating: show, count: 32)
        dto.name = "Episode"
        dto.type = .episode
        return try #require(VideoItem(dto))
    }

    /// A show stopped partway through one episode doesn't show up again with its next.
    @Test func upNextHasEachShowOnce() throws {
        let stopped = try episode("1", show: "a")
        let sameShow = try episode("2", show: "a")
        let other = try episode("3", show: "b")
        #expect(HomeShelves.upNext([stopped], [sameShow, other]).map(\.id) == [stopped.id, other.id])
    }
}
