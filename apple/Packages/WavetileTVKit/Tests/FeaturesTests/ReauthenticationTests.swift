import Foundation
import Testing
import os
@testable import JellyfinKit
@testable import Features

nonisolated private final class UnauthorizedProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data())
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

nonisolated private final class MemoryCredentials: SessionCredentials, Sendable {
    private let values = OSAllocatedUnfairLock(initialState: [String: String]())
    func string(for account: String) throws -> String? { values.withLock { $0[account] } }
    func set(_ value: String, for account: String) throws { values.withLock { $0[account] = value } }
    func remove(_ account: String) throws { _ = values.withLock { $0.removeValue(forKey: account) } }
}

@Suite(.serialized) @MainActor
struct ReauthenticationTests {
    @Test func recoveryKeepsTheAccountAndRenewsTheToken() async throws {
        let id = UUID().uuidString
        let defaults = UserDefaults(suiteName: id)!
        let store = SessionStore(credentials: MemoryCredentials(), defaults: defaults)
        defer {
            store.clear()
            defaults.removePersistentDomain(forName: id)
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [UnauthorizedProtocol.self]
        let auth = AuthService(identity: .init(clientName: "Test", version: "1", deviceName: "Test", deviceID: id), sessionConfiguration: config)
        let app = AppModel(deviceName: "Test", store: store, auth: auth)
        let session = ServerSession(serverURL: URL(string: "https://reauth.invalid")!, serverID: id, serverName: "Test", userID: id, userName: "Test")
        try app.didSignIn(session, token: "synthetic-expired")
        guard case let .signedIn(before) = app.phase else { Issue.record("Not signed in"); return }
        await before.library.api.checkAuthentication()
        for _ in 0..<100 where !app.needsReauthentication { await Task.yield() }
        #expect(app.needsReauthentication)
        var wrongAccount = session
        wrongAccount.userID = "different"
        #expect(throws: AppModel.ReauthenticationError.self) {
            try app.didSignIn(wrongAccount, token: "synthetic-wrong")
        }
        #expect(store.load()?.token == "synthetic-expired")
        try app.didSignIn(session, token: "synthetic-renewed")
        guard case let .signedIn(after) = app.phase else { Issue.record("Lost session"); return }
        #expect(before.library === after.library)
        #expect(before.home === after.home)
        #expect(store.load()?.token == "synthetic-renewed")
        #expect(!app.needsReauthentication)
        app.signOut()
        #expect(store.load() == nil)
        guard case .signedOut = app.phase else { Issue.record("Still signed in"); return }
    }
}
