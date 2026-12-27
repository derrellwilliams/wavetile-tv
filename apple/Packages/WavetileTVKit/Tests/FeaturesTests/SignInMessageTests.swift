import Foundation
import Get
import JellyfinKit
import Testing
@testable import Features

@MainActor
struct SignInMessageTests {
    private nonisolated static let home = "http://192.168.1.5:8096"
    private nonisolated static let homeName = "http://nas.local"
    private nonisolated static let tailscale = "http://nas.tail1234.ts.net:8096"
    private nonisolated static let internet = "https://music.example.com"

    private func message(_ code: URLError.Code, at address: String) throws -> String {
        SignInModel.message(for: URLError(code), address: try ServerAddress(address))
    }

    /// Raw system text never reaches the sign-in screen.
    @Test(arguments: [
        URLError.Code.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .timedOut,
        .secureConnectionFailed, .serverCertificateUntrusted, .networkConnectionLost,
    ], [home, tailscale, internet])
    func connectionErrorsArePlain(code: URLError.Code, address: String) throws {
        let text = try message(code, at: address)
        #expect(text != URLError(code).localizedDescription)
        #expect(text.hasPrefix("Can't") || text.hasPrefix("Your iPhone is offline"))
    }

    /// iOS reports a home address as offline when Local Network access is off. Tailscale and
    /// internet addresses don't use that permission.
    @Test func onlyAHomeAddressPointsToLocalNetwork() throws {
        #expect(try message(.notConnectedToInternet, at: Self.home).contains("Local Network"))
        #expect(try !message(.notConnectedToInternet, at: Self.tailscale).contains("Local Network"))
        #expect(try !message(.notConnectedToInternet, at: Self.internet).contains("Local Network"))
    }

    @Test(arguments: [URLError.Code.timedOut, .cannotConnectToHost, .cannotFindHost])
    func unreachableServersGetAdviceForTheirNetwork(code: URLError.Code) throws {
        #expect(try message(code, at: Self.homeName).contains("Wi-Fi"))
        let tailscale = try message(code, at: Self.tailscale)
        #expect(tailscale.contains("Tailscale") && !tailscale.contains("Wi-Fi"))
        let internet = try message(code, at: Self.internet)
        #expect(!internet.contains("Tailscale") && !internet.contains("Wi-Fi"))
    }

    /// Tailscale's IPv4 addresses (100.64.0.0/10) aren't trusted for HTTP, but get its advice.
    @Test(arguments: [URLError.Code.timedOut, .cannotConnectToHost])
    func aTailscaleIPv4AddressGetsTailscaleAdvice(code: URLError.Code) throws {
        let text = try message(code, at: "https://100.101.102.103:8096")
        #expect(text.contains("Tailscale") && !text.contains("Wi-Fi"))
    }

    /// HTTPS with a self-signed certificate, then nothing listening for HTTP.
    @Test func aCertificateErrorOutlivesTheHTTPAttempt() {
        let certificate = URLError(.serverCertificateUntrusted), refused = URLError(.cannotConnectToHost)
        #expect(SignInModel.moreTelling(certificate, refused).code == .serverCertificateUntrusted)
        #expect(SignInModel.moreTelling(refused, certificate).code == .serverCertificateUntrusted)
        #expect(SignInModel.moreTelling(nil, refused).code == .cannotConnectToHost)
        // HTTPS to a plain HTTP port fails this way; it says nothing about the server.
        #expect(SignInModel.moreTelling(URLError(.secureConnectionFailed), refused).code == .cannotConnectToHost)
    }

    @Test func aFailingServerIsntReportedMissing() {
        #expect(SignInModel.message(for: APIError.unacceptableStatusCode(503), fallback: "No server").contains("isn't ready"))
        #expect(SignInModel.message(for: APIError.unacceptableStatusCode(404), fallback: "No server") == "No server")
    }

    @Test func anUnknownErrorUsesTheFallback() {
        struct Unknown: Error {}
        #expect(SignInModel.message(for: Unknown(), fallback: "No server") == "No server")
        #expect(SignInModel.message(for: Unknown()) == "Sign in failed. Check your details and try again.")
    }
}
