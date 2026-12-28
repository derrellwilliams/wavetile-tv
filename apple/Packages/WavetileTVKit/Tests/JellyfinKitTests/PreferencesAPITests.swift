import Foundation
import Testing
import JellyfinAPI
@testable import JellyfinKit

struct PreferencesAPITests {
    @Test func remoteSubtitleIdentifiers() {
        var info = RemoteSubtitleInfo()
        for id in ["../movie", "abc?api_key", "bad%2fpath", ".", String(repeating: "a", count: 201)] {
            info.id = id
            #expect(SubtitleResult(info) == nil)
        }
        info.id = "OpenSubtitles_1234.srt"
        #expect(SubtitleResult(info)?.id == info.id)
    }

    /// What Jellyfin returns for a client's record: it adds Jellyfin Web's settings to every
    /// CustomPrefs, null when unset.
    @Test func nullCustomPrefsFromTheServerAreDropped() throws {
        let json = Data("""
            {"Id":"wavetiletv-letterboxd","Client":"wavetiletv","SortOrder":"Ascending","CustomPrefs":{
              "chromecastVersion":"stable","skipForwardLength":"30000","dashboardTheme":null,"tvhome":null,
              "wavetiletv.matches":"{}"}}
            """.utf8)
        let record = try LibraryClient.decodeDisplayPreferences(json)
        #expect(record.customPrefs == ["chromecastVersion": "stable", "skipForwardLength": "30000", "wavetiletv.matches": "{}"])
        #expect(record.client == "wavetiletv")
        #expect(record.sortOrder == .ascending)
    }

    @Test func aRecordWithoutCustomPrefsStillDecodes() throws {
        let record = try LibraryClient.decodeDisplayPreferences(Data(#"{"Id":"x","Client":"wavetiletv"}"#.utf8))
        #expect(record.customPrefs == nil)
    }
}
