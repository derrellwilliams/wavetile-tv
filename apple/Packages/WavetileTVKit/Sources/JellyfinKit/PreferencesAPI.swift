import Foundation

public extension LibraryClient {
    /// Wavetile TV's own client name for DisplayPreferences, so its keys never collide with
    /// Jellyfin Web or other apps.
    static let preferencesClient = "wavetiletv"

    /// Free-form per-user settings Jellyfin stores for a client (`DisplayPreferences.CustomPrefs`).
    func customPreferences(id: String) async throws -> [String: String] {
        try await displayPreferences(id: id).customPrefs ?? [:]
    }

    /// Replaces the custom preferences. The server overwrites the whole record on save, so the
    /// current record is read first and only `customPrefs` changes.
    func saveCustomPreferences(_ prefs: [String: String], id: String) async throws {
        var record = try await displayPreferences(id: id)
        record.customPrefs = prefs
        record.client = Self.preferencesClient
        let save = Paths.updateDisplayPreferences(displayPreferencesID: id, userID: session.userID, client: Self.preferencesClient, record)
        try await client.send(save)
    }

    /// Read as raw JSON: the server adds Jellyfin Web's `dashboardTheme` and `tvhome` to every
    /// record's CustomPrefs, as null when unset, and the SDK's `[String: String]` can't decode
    /// that, so every read would fail.
    private func displayPreferences(id: String) async throws -> DisplayPreferencesDto {
        let request = Paths.getDisplayPreferences(displayPreferencesID: id, userID: session.userID, client: Self.preferencesClient)
        return try Self.decodeDisplayPreferences(try await client.data(for: request).value)
    }

    /// Decodes a DisplayPreferences record, dropping null CustomPrefs values.
    internal static func decodeDisplayPreferences(_ data: Data) throws -> DisplayPreferencesDto {
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let prefs = object["CustomPrefs"] as? [String: Any] else {
            return try JSONDecoder().decode(DisplayPreferencesDto.self, from: data)
        }
        object["CustomPrefs"] = prefs.compactMapValues { $0 as? String }
        return try JSONDecoder().decode(DisplayPreferencesDto.self, from: JSONSerialization.data(withJSONObject: object))
    }
}
