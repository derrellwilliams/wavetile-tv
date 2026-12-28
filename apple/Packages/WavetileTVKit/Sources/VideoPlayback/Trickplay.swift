import Foundation
import JellyfinKit
import VideoLibrary

public extension LibraryClient {
    /// The scrub thumbnail layout for one version, or nil when the server made none.
    func trickplay(itemID: String, versionID: String) async -> TrickInfo? {
        guard let dto = try? await client.send(Paths.getItem(itemID: itemID, userID: session.userID), configure: { $0.timeoutInterval = 8 }).value
        else { return nil }
        return VideoItem(dto)?.trickplay[versionID]
    }

    /// One tile sheet as JPEG data, through the signed-in client (the token rides in a header,
    /// never the address). Nil on any failure or past 8 MB.
    func trickplaySheet(itemID: String, versionID: String, info: TrickInfo, sheet: Int) async -> Data? {
        guard sheet >= 0, sheet <= info.count, Short.safeID(itemID) != nil, Short.safeID(versionID) != nil else { return nil }
        let request = Paths.getTrickplayTileImage(itemID: itemID, width: info.width, index: sheet, mediaSourceID: versionID)
        guard let data = try? await client.send(request, configure: { $0.timeoutInterval = 8 }).value, data.count <= 8_000_000 else { return nil }
        return data
    }
}
