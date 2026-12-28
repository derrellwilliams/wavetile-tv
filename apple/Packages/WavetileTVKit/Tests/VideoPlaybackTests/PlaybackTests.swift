import Foundation
import JellyfinKit
import Testing
@testable import VideoLibrary
@testable import VideoPlayback

struct PlaybackURLTests {
    private let server = URL(string: "http://192.168.1.5:8096")!

    @Test func addsTheTokenOnce() throws {
        let url = try #require(PlaybackURL.withToken(server: server, path: "/Videos/x/master.m3u8?a=1", token: "t0k"))
        #expect(url.absoluteString == "http://192.168.1.5:8096/Videos/x/master.m3u8?a=1&api_key=t0k")
        let kept = try #require(PlaybackURL.withToken(server: server, path: "/Videos/x/stream?ApiKey=abc", token: "t0k"))
        #expect(!kept.absoluteString.contains("t0k"))
    }

    @Test(arguments: ["//evil.example/x", "http://evil.example/x", "x/y", "/a\\b", "@evil.example/x"])
    func refusesAnythingOffTheServer(path: String) {
        #expect(PlaybackURL.withToken(server: server, path: path, token: "t") == nil)
    }
}

struct PlanChoiceTests {
    private let server = URL(string: "https://tv.example.com")!

    private func source(directPlay: Bool, transcoding: String? = nil, id: String = "abc123") -> MediaSourceInfo {
        var info = MediaSourceInfo(useMostCompatibleTranscodingProfile: false)
        info.id = id
        info.isSupportsDirectPlay = directPlay
        info.transcodingURL = transcoding
        info.container = "mp4"
        info.runTimeTicks = 72_000_000_000
        return info
    }

    private func reply(_ sources: [MediaSourceInfo], error: PlaybackErrorCode? = nil) -> PlaybackInfoResponse {
        PlaybackInfoResponse(errorCode: error, mediaSources: sources, playSessionID: "session1")
    }

    @Test func directPlayWhenTheServerAllowsIt() throws {
        let plan = try LibraryClient.choose(reply([source(directPlay: true)]), itemID: "item", options: PlanOptions(), server: server, token: "secret", deviceID: "dev")
        #expect(plan.method == .directPlay)
        #expect(plan.url.path() == "/Videos/item/stream.mp4")
        #expect(plan.url.query()?.contains("static=true") == true)
        #expect(plan.version.seconds == 7200)
    }

    @Test func otherwiseTheServersStream() throws {
        let plan = try LibraryClient.choose(reply([source(directPlay: false, transcoding: "/videos/item/master.m3u8?x=1")]), itemID: "item", options: PlanOptions(), server: server, token: "secret", deviceID: "dev")
        #expect(plan.method == .transcode)
        #expect(plan.url.absoluteString.hasPrefix("https://tv.example.com/videos/item/master.m3u8?x=1&api_key="))
    }

    @Test func aStreamAddressOffTheServerIsRefused() {
        #expect(throws: PlaybackError.self) {
            try LibraryClient.choose(reply([source(directPlay: false, transcoding: "https://evil.example/x.m3u8")]), itemID: "item", options: PlanOptions(), server: server, token: "secret", deviceID: "dev")
        }
    }

    @Test func noSourceSaysWhy() {
        #expect(throws: PlaybackError.noCompatibleStream) {
            try LibraryClient.choose(reply([], error: .noCompatibleStream), itemID: "item", options: PlanOptions(), server: server, token: "secret", deviceID: "dev")
        }
    }

    @Test func missingVersionNeverUsesAnotherCutsTracks() {
        #expect(throws: PlaybackError.noPlayableVersion) {
            try LibraryClient.choose(reply([source(directPlay: true)]), itemID: "item", options: PlanOptions(versionID: "gone"), server: server, token: "t", deviceID: "d")
        }
    }

    @Test func picksTheAskedVersion() throws {
        let options = PlanOptions(versionID: "second")
        let plan = try LibraryClient.choose(reply([source(directPlay: true, id: "first"), source(directPlay: true, id: "second")]), itemID: "item", options: options, server: server, token: "t", deviceID: "d")
        #expect(plan.version.id == "second")
        #expect(plan.versions.count == 2)
    }

    @Test func profileCarriesSubtitlesInTheManifest() {
        let profile = AppleProfile.make()
        #expect(profile.transcodingProfiles?.first?.enableSubtitlesInManifest == true)
        #expect(profile.transcodingProfiles?.first?.protocol == .hls)
        #expect(profile.subtitleProfiles?.contains { $0.format == "pgssub" && $0.method == .encode } == true)
        #expect(profile.subtitleProfiles?.contains { $0.format == "srt" && $0.method == .hls } == true)
    }
}

struct SubtitleChoiceTests {
    private func track(_ index: Int, _ language: String, forced: Bool = false, sdh: Bool = false) -> SubtitleTrack {
        SubtitleTrack(index: index, label: language, language: language, isForced: forced, isSDH: sdh, isExternal: false, isDefault: false, isText: true, isEmbeddedInMP4: false)
    }

    @Test func aLanguagePrefersFullDialogue() {
        let tracks = [track(3, "eng", forced: true), track(4, "eng", sdh: true), track(5, "eng"), track(6, "fre")]
        #expect(SubtitleChoice.language("eng").resolve(in: tracks) == .some(5))
        #expect(SubtitleChoice.language("spa").resolve(in: tracks) == nil)
        #expect(SubtitleChoice.off.resolve(in: tracks) == .some(nil))
        #expect(SubtitleChoice.track(9).resolve(in: tracks) == nil)
    }

    @Test func savedChoicesAreChecked() throws {
        let defaults = try #require(UserDefaults(suiteName: "SubtitleChoiceTests"))
        let choices = SubtitleChoices(defaults: defaults)
        choices.save(.language("eng"), for: "item1")
        #expect(choices.choice(for: "item1") == .language("eng"))
        defaults.set(Data(#""t:99999""#.utf8), forKey: "subtitle.item2")
        #expect(choices.choice(for: "item2") == nil)
        #expect(choices.choice(for: "../x") == nil)
    }
}

struct SegmentTests {
    @Test func badSpansAreDropped() {
        let segments = Segment.from([
            MediaSegmentDto(endTicks: 900_000_000, startTicks: 300_000_000, type: .intro),
            MediaSegmentDto(endTicks: 100, startTicks: 200, type: .outro),
            MediaSegmentDto(endTicks: 900, startTicks: 0, type: .commercial),
        ])
        #expect(segments == [Segment(kind: .intro, start: 30, end: 90)])
        #expect(Segment.active(segments, at: 45)?.skipLabel == "Skip Intro")
        #expect(Segment.active(segments, at: 89.5) == nil)
    }
}

struct DownloadCaptionTests {
    private func embedded(_ index: Int, _ code: String) -> SubtitleTrack {
        SubtitleTrack(index: index, label: code, language: code, isForced: false, isSDH: false,
                      isExternal: false, isDefault: true, isText: true, isEmbeddedInMP4: true)
    }

    @Test func embeddedEvenWithoutSavedCues() {
        let english = embedded(3, "eng")
        #expect(DownloadCaptions.selected(choice: nil, saved: [], original: [english]) == english)
        #expect(DownloadCaptions.selected(choice: .off, saved: [english], original: [english]) == nil)
        #expect(DownloadCaptions.nativeIndex(track: english, original: [english], languages: ["es", "en-US"]) == 1)
        #expect(DownloadCaptions.nativeIndex(track: english, original: [], languages: ["en"]) == nil)
        #expect(DownloadCaptions.nativeIndex(track: english, original: [english], languages: ["fr"]) == nil)
    }

    @Test func duplicateLanguagesNeedMatchingOrder() {
        let tracks = [embedded(3, "eng"), embedded(5, "eng")]
        #expect(DownloadCaptions.nativeIndex(track: tracks[1], original: tracks, languages: ["en", "en"]) == 1)
        #expect(DownloadCaptions.nativeIndex(track: tracks[1], original: tracks, languages: ["en"]) == nil)
    }
}

struct TrickplayTests {
    private let info = TrickInfo(width: 320, height: 180, tileWidth: 10, tileHeight: 5, count: 120, interval: 10000)!

    @Test func findsTheSheetAndSpotForAMoment() {
        #expect(info.thumb(at: 0) == .init(sheet: 0, x: 0, y: 0))
        #expect(info.thumb(at: 35) == .init(sheet: 0, x: 960, y: 0))
        #expect(info.thumb(at: 125) == .init(sheet: 0, x: 640, y: 180))
        #expect(info.thumb(at: 500) == .init(sheet: 1, x: 0, y: 0))
        #expect(info.thumb(at: 99999) == .init(sheet: 2, x: 2880, y: 180)) // the last picture (119)
        #expect(info.thumb(at: -5) == .init(sheet: 0, x: 0, y: 0))
        #expect(info.thumb(at: .nan) == .init(sheet: 0, x: 0, y: 0))
        #expect(info.thumb(at: .infinity) == .init(sheet: 0, x: 0, y: 0))
        #expect(info.thumb(at: 1e300) == .init(sheet: 2, x: 2880, y: 180))
    }

    @Test func refusesNumbersOutOfRange() {
        #expect(TrickInfo(width: 320, height: 180, tileWidth: 0, tileHeight: 10, count: 10, interval: 10000) == nil)
        #expect(TrickInfo(width: 320, height: 180, tileWidth: 10, tileHeight: 10, count: 10, interval: 5) == nil)
        #expect(TrickInfo(width: 9000, height: 180, tileWidth: 10, tileHeight: 10, count: 10, interval: 10000) == nil)
        #expect(TrickInfo(width: nil, height: 180, tileWidth: 10, tileHeight: 10, count: 10, interval: 10000) == nil)
    }

    @Test func picksTheSizeNearestTheOneWanted() {
        let small = TrickInfo(width: 160, height: 90, tileWidth: 10, tileHeight: 10, count: 10, interval: 10000)!
        let large = TrickInfo(width: 320, height: 180, tileWidth: 10, tileHeight: 10, count: 10, interval: 10000)!
        #expect(TrickInfo.pick([small, large], wanted: 300) == large)
        #expect(TrickInfo.pick([small, large], wanted: 100) == small)
        #expect(TrickInfo.pick([], wanted: 320) == nil)
    }
}
