import Foundation
import JellyfinKit

/// The queries behind Home, the same ones `src/api/library.ts` makes.
public extension LibraryClient {
    private static var shelfLimit: Int { 20 }

    /// Movies and episodes stopped partway, latest first.
    func resumable() async throws -> [VideoItem] {
        let params = Paths.GetResumeItemsParameters(userID: session.userID, limit: Self.shelfLimit, mediaTypes: [.video])
        return items(try await client.send(Paths.getResumeItems(parameters: params)).value.items)
    }

    /// The next episode of each show being watched, without the ones `resumable` already has.
    func nextUp() async throws -> [VideoItem] {
        let params = Paths.GetNextUpParameters(userID: session.userID, limit: Self.shelfLimit, enableResumable: false)
        return items(try await client.send(Paths.getNextUp(parameters: params)).value.items)
    }

    func recentlyAdded(_ kind: BaseItemKind) async throws -> [VideoItem] {
        let params = Paths.GetLatestMediaParameters(
            userID: session.userID, includeItemTypes: [kind], limit: Self.shelfLimit, isGroupItems: true
        )
        return items(try await client.send(Paths.getLatestMedia(parameters: params)).value)
    }

    func artworkURL(_ art: Art?, maxPixelWidth: Int) -> URL? {
        art.flatMap { imageURL(itemID: $0.itemID, kind: $0.kind.rawValue, tag: $0.tag, maxPixelWidth: maxPixelWidth) }
    }

    /// Without repeats, which would break a list keyed by ID.
    private func items(_ dtos: [BaseItemDto]?) -> [VideoItem] {
        var seen = Set<String>()
        return (dtos ?? []).compactMap(VideoItem.init).filter { seen.insert($0.id).inserted }
    }
}
