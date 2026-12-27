import Foundation
import Get

/// The signed-in account's connection to its server. Queries for movies and shows are in
/// `VideoLibrary`; this has what every screen needs.
public struct LibraryClient: Sendable {
    public let session: ServerSession
    package let client: JellyfinAPI.JellyfinClient

    public init(session: ServerSession, token: String, auth: AuthService) {
        self.session = session
        self.client = auth.makeClient(for: session.serverURL, token: token)
    }

    /// Checks credentials after a media failure; only a server 401 triggers recovery.
    public func checkAuthentication() async {
        _ = try? await client.send(Paths.getCurrentUser) {
            $0.timeoutInterval = 6
            $0.cachePolicy = .reloadIgnoringLocalCacheData
        }
    }

    /// The account's profile picture, or nil without one. Throws when the server can't be asked.
    public func avatarURL() async throws -> URL? {
        let user = try await client.send(Paths.getCurrentUser).value
        // The tag changes the URL when the picture does, which keeps image caches correct.
        guard let id = user.id, let tag = user.primaryImageTag else { return nil }
        return client.url(with: Paths.getUserImage(parameters: .init(userID: id, tag: tag)))
    }

    /// Jellyfin image endpoints are unauthenticated, so no token goes in the URL.
    /// `tag` makes the URL change when artwork changes, which keeps image caches correct.
    public func imageURL(itemID: String, kind: String, tag: String, maxPixelWidth: Int) -> URL? {
        let params = Paths.GetItemImageParameters(maxWidth: maxPixelWidth, quality: 90, tag: tag)
        return client.url(with: Paths.getItemImage(itemID: itemID, imageType: kind, parameters: params))
    }
}
