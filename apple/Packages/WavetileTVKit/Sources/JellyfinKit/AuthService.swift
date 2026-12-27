import Foundation
import Get
@_exported import JellyfinAPI

/// Server validation and sign-in (Quick Connect or username/password).
public struct AuthService: Sendable {
    public let identity: ClientIdentity
    public let authorization: SessionAuthorization?
    private let sessionConfiguration: URLSessionConfiguration

    public init(identity: ClientIdentity, sessionConfiguration: URLSessionConfiguration = .default, authorization: SessionAuthorization? = nil) {
        self.authorization = authorization
        self.identity = identity
        self.sessionConfiguration = sessionConfiguration
    }

    public func withAuthorization(_ authorization: SessionAuthorization) -> AuthService {
        AuthService(identity: identity, sessionConfiguration: sessionConfiguration, authorization: authorization)
    }

    public struct ServerInfo: Sendable, Equatable {
        public let address: ServerAddress
        public let id: String
        public let name: String
        public let version: String?
        public let isQuickConnectEnabled: Bool
    }

    public enum AuthError: Error, Equatable {
        case notAJellyfinServer
        case setupIncomplete
        case quickConnectDisabled
        case missingUser
        /// Plain HTTP to a host outside the local network would send the password and token in cleartext.
        case insecureTransport
    }

    /// The server, or a proxy in front of it, answered with a 5xx: it's there, but starting up or failing.
    public static func isServerUnavailable(_ error: any Error) -> Bool {
        if case let APIError.unacceptableStatusCode(code) = error { return (500...599).contains(code) }
        return false
    }

    public enum QuickConnectEvent: Sendable, Equatable {
        case code(String)
        case signedIn(ServerSession, token: String)
    }

    public func makeClient(for url: URL, token: String? = nil) -> JellyfinAPI.JellyfinClient {
        JellyfinAPI.JellyfinClient(
            configuration: .init(
                url: url,
                accessToken: token,
                client: identity.clientName,
                deviceName: identity.deviceName,
                deviceID: identity.deviceID,
                version: identity.version
            ),
            delegate: ServerIdentityCheck(authorization: token == nil ? nil : authorization),
            sessionConfiguration: sessionConfiguration,
            sessionDelegate: RedirectGuard.shared
        )
    }

    /// Confirms the address is a usable Jellyfin server and whether Quick Connect is on.
    public func validate(_ address: ServerAddress) async throws -> ServerInfo {
        // Enforced here, not left to ATS: its local-networking and media exceptions can let HTTP through.
        guard address.transportWarning != .insecureRemote else { throw AuthError.insecureTransport }
        let client = makeClient(for: address.url)
        let info: PublicSystemInfo
        do {
            info = try await client.send(Paths.getPublicSystemInfo).value
        } catch is DecodingError {
            throw AuthError.notAJellyfinServer
        }
        // The ID is what `ServerIdentity` later checks an HTTP address against, so it can't be blank.
        guard let id = ServerText.nonBlank(info.id) else { throw AuthError.notAJellyfinServer }
        guard info.isStartupWizardCompleted != false else { throw AuthError.setupIncomplete }

        // Endpoint returns a bare JSON boolean; treat any failure as "disabled".
        let enabledData = try? await client.send(Paths.getQuickConnectEnabled).value
        let quickConnect = enabledData.flatMap { try? JSONDecoder().decode(Bool.self, from: $0) } ?? false

        return ServerInfo(
            address: address,
            id: id,
            name: info.serverName ?? address.url.host() ?? "Jellyfin",
            version: info.version,
            isQuickConnectEnabled: quickConnect
        )
    }

    /// Emits the code to show the user, then the session once they approve it in another Jellyfin client.
    /// Cancel the consuming task to stop polling.
    public func quickConnect(_ server: ServerInfo, pollSeconds: Int = 3) -> AsyncThrowingStream<QuickConnectEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard server.isQuickConnectEnabled else { throw AuthError.quickConnectDisabled }
                    let client = makeClient(for: server.address.url)
                    for try await event in client.quickConnect.connect(poll: pollSeconds) {
                        switch event {
                        case let .polling(code):
                            continuation.yield(.code(code))
                        case let .authenticated(secret):
                            let result = try await client.signIn(quickConnectSecret: secret)
                            let (session, token) = try makeSession(server, result)
                            continuation.yield(.signedIn(session, token: token))
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func signIn(_ server: ServerInfo, username: String, password: String) async throws -> (ServerSession, token: String) {
        let client = makeClient(for: server.address.url)
        let result = try await client.signIn(username: username, password: password)
        return try makeSession(server, result)
    }

    /// Revokes the token server-side. Local state should be cleared regardless of the outcome.
    public func signOut(_ session: ServerSession, token: String) async {
        try? await makeClient(for: session.serverURL, token: token).signOut()
    }

    private func makeSession(_ server: ServerInfo, _ result: AuthenticationResult) throws -> (ServerSession, token: String) {
        guard let token = result.accessToken else { throw JellyfinAPI.JellyfinClient.ClientError.noAccessToken }
        guard let user = result.user, let userID = ServerText.nonBlank(user.id) else { throw AuthError.missingUser }
        let session = ServerSession(
            serverURL: server.address.url,
            serverID: ServerText.nonBlank(result.serverID) ?? server.id,
            serverName: server.name,
            userID: userID,
            userName: user.name ?? "User"
        )
        return (session, token)
    }
}
