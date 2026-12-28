import Foundation
import Get

/// The signed-in account's connection to its server. Queries for movies and shows are in
/// `VideoLibrary`; this has what every screen needs.
public struct LibraryClient: Sendable {
    public let session: ServerSession
    package let client: JellyfinAPI.JellyfinClient
    private let authorization: SessionAuthorization?
    private let initialToken: String
    private let identity: ClientIdentity

    public init(session: ServerSession, token: String, auth: AuthService) {
        self.session = session
        self.client = auth.makeClient(for: session.serverURL, token: token)
        authorization = auth.authorization
        initialToken = token
        identity = auth.identity
    }

    /// This device's ID as the server knows it (stream addresses carry it).
    package var deviceID: String { client.configuration.deviceID }

    /// The token, for a media address the player fetches itself (it can't run the request hook),
    /// or nil until the server has proved it is the one signed in to. Never log what it goes into.
    package func mediaToken() async -> String? {
        guard await ServerIdentity.shared.confirmToken(to: session.serverURL) else { return nil }
        let token = authorization?.token ?? initialToken
        return token.isEmpty ? nil : token
    }

    /// `Authorization: MediaBrowser ...` with the token, for a transfer the SDK doesn't run (a
    /// download), or nil until the server has proved itself. A header keeps the token out of the
    /// address, so it never lands in server logs or the system's transfer records.
    package func mediaHeaders() async -> [String: String]? {
        guard let token = await mediaToken() else { return nil }
        func quote(_ value: String) -> String { "\"\(value.replacingOccurrences(of: "\"", with: ""))\"" }
        let value = "MediaBrowser Client=\(quote(identity.clientName)), Device=\(quote(identity.deviceName)), "
            + "DeviceId=\(quote(identity.deviceID)), Version=\(quote(identity.version)), Token=\(quote(token))"
        return ["Authorization": value]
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
