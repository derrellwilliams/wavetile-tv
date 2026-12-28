import Foundation
import JellyfinKit
import Observation

@Observable
final class SignInModel {
    enum Route: Hashable {
        case quickConnect
        case password
    }

    var addressText = ""
    var path: [Route] = []
    private(set) var server: AuthService.ServerInfo?
    private(set) var isWorking = false
    private(set) var quickConnectCode: String?
    var errorMessage: String?
    /// Opened over a signed-in account whose session expired, not as the first screen.
    let isReauthenticating: Bool

    private let app: AppModel
    private let authorizationID: UUID
    private var quickConnectTask: Task<Void, Never>?

    init(app: AppModel) {
        self.app = app
        self.authorizationID = app.authorizationID
        if case let .signedIn(current) = app.phase {
            addressText = current.session.serverURL.absoluteString
            isReauthenticating = true
        } else {
            isReauthenticating = false
        }
    }

    var transportWarning: ServerAddress.TransportWarning? {
        (try? ServerAddress(addressText))?.transportWarning
    }

    func connect() async {
        // Go on the keyboard still submits while Continue is disabled.
        guard !isWorking else { return }
        errorMessage = nil
        isWorking = true
        defer { isWorking = false }
        do {
            var connectionError: URLError?
            // Something answered but isn't a Jellyfin server we can use (a router's page on 443, a 404).
            var answerError: (any Error)?
            for address in try ServerAddress.candidates(for: addressText) {
                do {
                    let info = try await app.auth.validate(address)
                    // Signing in again: the password only goes to the server this account is on.
                    if case let .signedIn(current) = app.phase,
                       !ServerIdentity.isSameServer(info.id, current.session.serverID) {
                        throw AppModel.ReauthenticationError.wrongAccount
                    }
                    server = info
                    // Show what actually connected so the HTTP warning reflects reality.
                    addressText = address.url.absoluteString
                    path = [info.isQuickConnectEnabled ? .quickConnect : .password]
                    return
                } catch let error as URLError {
                    // Wrong scheme/port shows up as a transport error; try the next one.
                    connectionError = Self.moreTelling(connectionError, error)
                } catch let error as AppModel.ReauthenticationError {
                    throw error
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // Jellyfin may still be on the next candidate (http, after a router answers on https).
                    if answerError == nil { answerError = error }
                }
            }
            // An answer says more than a failed connection on the other scheme.
            if let answerError { throw answerError }
            if let connectionError { throw connectionError }
        } catch is CancellationError {
            // Closing the sheet mid-request isn't a server problem.
        } catch {
            // The fallback is for a website answering in Jellyfin's place (a 404).
            errorMessage = Self.message(
                for: error,
                address: try? ServerAddress(addressText),
                fallback: "No Jellyfin server answered at that address. Check it and try again."
            )
        }
    }

    func startQuickConnect() {
        guard let server else { return }
        quickConnectTask?.cancel()
        quickConnectCode = nil
        errorMessage = nil
        quickConnectTask = Task {
            do {
                for try await event in app.auth.quickConnect(server) {
                    switch event {
                    case let .code(code):
                        quickConnectCode = code
                    case let .signedIn(session, token):
                        try Task.checkCancellation()
                        try completeSignIn(session, token: token)
                    }
                }
            } catch is CancellationError {
            } catch {
                errorMessage = Self.message(for: error, address: server.address)
            }
        }
    }

    func stopQuickConnect() {
        quickConnectTask?.cancel()
        quickConnectTask = nil
    }

    func signIn(username: String, password: String) async {
        guard let server, !isWorking else { return }
        errorMessage = nil
        isWorking = true
        defer { isWorking = false }
        do {
            let (session, token) = try await app.auth.signIn(server, username: username, password: password)
            try Task.checkCancellation()
            try completeSignIn(session, token: token)
        } catch {
            errorMessage = Self.message(for: error, address: server.address)
        }
    }

    private func completeSignIn(_ session: ServerSession, token: String) throws {
        // Ignore a sign-in response after sign-out or another account became active.
        guard authorizationID == app.authorizationID else { throw CancellationError() }
        try app.didSignIn(session, token: token)
    }

    /// Of two failed attempts at one address (HTTPS and HTTP), the error worth showing: a bad
    /// certificate means a server is there, whatever the other attempt ran into.
    static func moreTelling(_ first: URLError?, _ second: URLError) -> URLError {
        guard let first, isCertificateError(first) else { return second }
        return first
    }

    private static func isCertificateError(_ error: URLError) -> Bool {
        switch error.code {
        case .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot: true
        default: false
        }
    }

    /// `address` picks the advice for a failed connection: home network, Tailscale or internet.
    static func message(
        for error: any Error,
        address: ServerAddress? = nil,
        fallback: String = "Sign in failed. Check your details and try again."
    ) -> String {
        switch error {
        case AppModel.ReauthenticationError.wrongAccount:
            "Sign in to the same server and account to keep your downloads. To switch accounts, close this sheet and sign out in Settings."
        case ServerAddress.InputError.empty: "Enter your server address."
        case ServerAddress.InputError.invalid: "That doesn't look like a valid address."
        case AuthService.AuthError.notAJellyfinServer: "No Jellyfin server found at that address."
        case AuthService.AuthError.setupIncomplete: "Finish setting up this server in a browser first."
        case AuthService.AuthError.quickConnectDisabled: "Quick Connect is turned off on this server."
        case AuthService.AuthError.insecureTransport:
            "This server uses plain HTTP over the internet. Use an HTTPS address, or its .ts.net name on Tailscale."
        case let error as URLError where error.code == .appTransportSecurityRequiresSecureConnection:
            "This server uses plain HTTP over the internet. Use an HTTPS address."
        case let error as URLError: connectionMessage(for: error, address: address)
        case _ where AuthService.isServerUnavailable(error):
            "The server answered but isn't ready. Try again in a minute."
        default: fallback
        }
    }

    #if os(tvOS)
    private static let device = "Apple TV"
    #else
    private static let device = "iPhone"
    #endif

    private static func connectionMessage(for error: URLError, address: ServerAddress?) -> String {
        let isTailscale = address?.isTailscale ?? false
        // Tailscale names count as local for security, but the same Wi-Fi doesn't help them.
        let isHome = !isTailscale && address?.isLocalNetwork ?? false
        if isCertificateError(error) || error.code == .secureConnectionFailed {
            return "Can't connect securely to that server. Check the address and the server's HTTPS certificate."
        }
        switch error.code {
        // iOS also reports "offline" for a home address when Local Network access is off.
        case .notConnectedToInternet where isHome:
            return "Can't reach your home network. Check your Wi-Fi, and that Wavetile TV is on in Settings → Privacy & Security → Local Network."
        case .notConnectedToInternet, .dataNotAllowed:
            return "Your \(device) is offline. Connect to the internet and try again."
        // Home and Tailscale names only resolve on their own network, so a correct one fails away from it.
        case .cannotFindHost, .dnsLookupFailed:
            if isTailscale { return "Can't find that server. Check that Tailscale is connected, then the spelling." }
            if isHome { return "Can't find that server. Check that you're on its Wi-Fi, then the spelling." }
            return "Can't find that address. Check the spelling."
        default:
            if isTailscale { return "Can't reach that server. Check that it's running and Tailscale is connected." }
            if isHome { return "Can't reach that server. Check that it's running and you're on the same Wi-Fi." }
            return "Can't reach that server. Check the address and that the server is running."
        }
    }
}
