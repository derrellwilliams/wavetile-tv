#if os(iOS)
import JellyfinKit
import UIKit
import VideoLibrary
import VideoPlayback

/// The server's scrub thumbnails for one stream: fetches tile sheets as needed, keeps the last
/// few decoded, and cuts out the picture for a moment. Apple's player on iPhone only previews
/// from HLS I-frame playlists, which Jellyfin doesn't make, so the app shows these itself.
@MainActor
final class ScrubThumbnails {
    private let api: LibraryClient
    private let itemID: String
    private let versionID: String
    let info: TrickInfo
    private var sheets: [(index: Int, image: CGImage)] = []
    /// When each sheet last failed. A failure can be a passing network drop, so it's tried again
    /// after a pause rather than given up on for the rest of the film.
    private var failed: [Int: Date] = [:]
    private static let retryAfter: TimeInterval = 15
    private var pending: [Int: Task<CGImage?, Never>] = [:]

    init(api: LibraryClient, itemID: String, versionID: String, info: TrickInfo) {
        self.api = api
        self.itemID = itemID
        self.versionID = versionID
        self.info = info
    }

    /// The picture for `seconds`, or nil when its sheet can't be had.
    func image(at seconds: Double) async -> UIImage? {
        let thumb = info.thumb(at: seconds)
        guard let sheet = await sheet(thumb.sheet) else { return nil }
        let rect = CGRect(x: thumb.x, y: thumb.y, width: info.width, height: info.height)
        // A sheet may be shorter than the layout says (the last one): nothing to show then.
        guard rect.maxX <= CGFloat(sheet.width), rect.maxY <= CGFloat(sheet.height), let cut = sheet.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cut)
    }

    private func sheet(_ index: Int) async -> CGImage? {
        if let hit = sheets.first(where: { $0.index == index }) { return hit.image }
        if let at = failed[index], Date().timeIntervalSince(at) < Self.retryAfter { return nil }
        if let task = pending[index] { return await task.value }
        let api = api, itemID = itemID, versionID = versionID, info = info
        let task = Task<CGImage?, Never> {
            guard let data = await api.trickplaySheet(itemID: itemID, versionID: versionID, info: info, sheet: index) else { return nil }
            return await Task.detached { UIImage(data: data)?.cgImage }.value
        }
        pending[index] = task
        let image = await task.value
        pending[index] = nil
        guard let image else {
            failed[index] = Date()
            return nil
        }
        failed[index] = nil
        // A 320-wide sheet of 10×10 is about 23 MB decoded: keep two (scrubbing rarely spans more).
        sheets.removeAll { $0.index == index }
        sheets.append((index, image))
        if sheets.count > 2 { sheets.removeFirst() }
        return image
    }
}
#endif
