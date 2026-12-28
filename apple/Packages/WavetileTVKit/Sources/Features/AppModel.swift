import DesignSystem
import Foundation
import JellyfinKit
import Observation
import SwiftUI

/// Root app state: who is signed in, and the selected theme.
@Observable
public final class AppModel {
    public enum Phase {
        case launching
        case signedOut
        case signedIn(SignedIn)
    }

    public struct SignedIn {
        public let session: ServerSession
        let library: LibraryStore
        let home: HomeModel
        let player: PlayerModel
        let downloads: DownloadsStore

        init(session: ServerSession, library: LibraryStore) {
            self.session = session
            self.library = library
            let home = HomeModel(store: library)
            self.home = home
            let downloads = DownloadsStore(session: session, api: library.api)
            self.downloads = downloads
            player = PlayerModel(store: library, downloads: downloads)
            // Shelves catch up with what was just watched.
            player.onClose = { Task { await home.load() } }
            Connectivity.shared.onNetworkChange = { [weak downloads] strict in await downloads?.networkChanged(strict: strict) }
        }
    }

    public private(set) var phase: Phase = .launching
    /// The server rejected the saved token. Each window says so and opens its own sign-in sheet.
    var needsReauthentication = false
    private var authorization: SessionAuthorization?
    private(set) var authorizationID = UUID()
    public let auth: AuthService
    #if DEBUG
    /// Set on the `-showSignIn` stand-in: a sign-in there calls this instead of signing in.
    @ObservationIgnored var finishSignInAsStandIn: (() -> Void)?
    #endif
    private let store: SessionStore
    public var theme: Theme {
        didSet { UserDefaults.standard.set(theme.id, forKey: "themeID") }
    }

    public init(deviceName: String, store: SessionStore = SessionStore(), auth: AuthService? = nil) {
        self.auth = auth ?? AuthService(identity: .load(deviceName: deviceName))
        self.store = store
        let savedTheme = UserDefaults.standard.string(forKey: "themeID")
        self.theme = Theme.all.first { $0.id == savedTheme } ?? .dark
        _ = Connectivity.shared
        // Once per launch, here rather than in a view's init (which re-runs on every app body update).
        BrandFont.register()
        ImageCaching.configure()
        BrandFont.applyNavigationBarAppearance()
    }

    /// Restores the saved session from the Keychain. Synchronous so the first frame is already correct.
    public func restore() {
        guard case .launching = phase else { return }
        guard let (session, token) = store.load() else {
            phase = .signedOut
            return
        }
        guard Self.isTransportAllowed(session.serverURL) else {
            // A session that can't be used again shouldn't leave its token in the Keychain.
            store.clear()
            phase = .signedOut
            return
        }
        activate(session, token: token)
    }

    /// The token never goes over plain HTTP to a host outside the home network.
    private static func isTransportAllowed(_ url: URL) -> Bool {
        (try? ServerAddress(url.absoluteString))?.transportWarning != .insecureRemote
    }

    enum ReauthenticationError: Error { case wrongAccount }

    public func didSignIn(_ session: ServerSession, token: String) throws {
        #if DEBUG
        if let finishSignInAsStandIn {
            // The `-showSignIn` stand-in: the real app keeps its account; end the session this
            // sign-in just made on the server, then go back to the real app.
            Task.detached { [auth] in await auth.signOut(session, token: token) }
            finishSignInAsStandIn()
            return
        }
        #endif
        if case let .signedIn(current) = phase {
            guard current.session.serverID == session.serverID,
                  current.session.userID == session.userID,
                  current.session.serverURL == session.serverURL else {
                throw ReauthenticationError.wrongAccount
            }
            try store.save(session, token: token)
            authorization?.replaceToken(token)
            needsReauthentication = false
            return
        }
        try store.save(session, token: token)
        activate(session, token: token)
    }

    private func activate(_ session: ServerSession, token: String) {
        // First, so nothing built below can send the token to an HTTP address that hasn't proved itself.
        ServerIdentity.shared.register(session.serverURL, serverID: session.serverID)
        let id = UUID()
        let authorization = SessionAuthorization(token: token) { [weak self] in
            Task { @MainActor in
                guard let self, self.authorizationID == id,
                      self.authorization?.isRejected == true,
                      case .signedIn = self.phase else { return }
                self.needsReauthentication = true
            }
        }
        self.authorization = authorization
        authorizationID = id
        let library = LibraryStore(session: session, token: token, auth: auth.withAuthorization(authorization))
        Connectivity.shared.server = .init(url: session.serverURL, id: session.serverID)
        phase = .signedIn(SignedIn(session: session, library: library))
    }

    public func signOut() {
        guard case let .signedIn(account) = phase else { return }
        Connectivity.shared.server = nil
        Connectivity.shared.onNetworkChange = nil
        account.player.close()
        // Downloads belong to this account.
        account.downloads.signOut()
        // The cached library belongs to this account too.
        account.library.letterboxd.signOut()
        account.library.cache.clear()
        // Artwork belongs to this account; don't leave it on disk.
        ImageCaching.removeAll()
        if let (session, token) = store.load() {
            Task.detached { [auth] in await auth.signOut(session, token: token) }
        }
        authorizationID = UUID()
        authorization = nil
        needsReauthentication = false
        store.clear()
        phase = .signedOut
    }
}

#if DEBUG
/// Preview/test factory that skips the Keychain. Debug only, so the sample data stays out of Release.
extension AppModel {
    static let previewSession = ServerSession(
        serverURL: URL(string: "https://tv.example.com")!, serverID: "preview-server", serverName: "Home Server",
        userID: "preview-user", userName: "Preview"
    )

    /// The app's model, or the sample library with `-sampleLibrary` (screenshots, no server).
    public static func launch(deviceName: String) -> AppModel {
        DebugFlags.sampleLibrary ? preview() : AppModel(deviceName: deviceName)
    }

    static func preview(signedIn: Bool = true) -> AppModel {
        let model = AppModel(deviceName: "Preview", store: SessionStore(keychain: Keychain(service: "preview"), defaults: UserDefaults(suiteName: "preview")!))
        model.phase = signedIn
            ? .signedIn(SignedIn(session: previewSession, library: LibraryStore(session: previewSession, token: "", auth: model.auth)))
            : .signedOut
        if case let .signedIn(account) = model.phase {
            account.home.useSample()
            account.downloads.isSample = true
        }
        return model
    }
}
#else
extension AppModel {
    public static func launch(deviceName: String) -> AppModel { AppModel(deviceName: deviceName) }
}
#endif
