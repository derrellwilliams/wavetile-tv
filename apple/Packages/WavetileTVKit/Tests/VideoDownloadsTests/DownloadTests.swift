import Foundation
import JellyfinKit
import Testing
@testable import VideoDownloads
import VideoLibrary

private func item(_ id: String, kind: BaseItemKind = .movie, series: String? = nil, season: Int? = nil, episode: Int? = nil, played: Bool = false) -> VideoItem {
    var dto = BaseItemDto()
    dto.id = id
    dto.type = kind
    dto.name = "Item \(id.suffix(2))"
    dto.runTimeTicks = 72_000_000_000
    dto.seriesID = series
    dto.parentIndexNumber = season
    dto.indexNumber = episode
    if played { dto.userData = UserItemDataDto(isPlayed: true, key: "") }
    return VideoItem(dto)!
}

private func record(_ id: String, state: DownloadRecord.State = .queued, estimate: Int64 = 1_000_000_000, bytes: Int64 = 0, kind: DownloadRecord.Kind = .converted, added: TimeInterval = 0, of given: VideoItem? = nil) -> DownloadRecord {
    var entry = DownloadRecord(item: given ?? item(id), kind: kind, versionID: "v\(id.prefix(8))", container: "mp4", quality: .standard, estimate: estimate, addedAt: Date(timeIntervalSince1970: added))
    entry.state = state
    entry.bytes = bytes
    return entry
}

private let idA = String(repeating: "a", count: 32)
private let idB = String(repeating: "b", count: 32)
private let idC = String(repeating: "c", count: 32)

struct DownloadRulesTests {
    @Test func fileNamesComeFromTheIDOnly() {
        #expect(DownloadRules.fileName(id: idA, kind: .original, container: "mov,mp4,m4a") == "\(idA).mov")
        #expect(DownloadRules.fileName(id: idA, kind: .original, container: "mkv") == "\(idA).mp4")
        #expect(DownloadRules.fileName(id: idA, kind: .converted, container: "mov") == "\(idA).mp4")
        #expect(DownloadRules.fileName(id: "../../etc", kind: .original, container: "../x") == "etc.mp4")
        #expect(DownloadRules.isSafeFileName("\(idA).mp4"))
        #expect(!DownloadRules.isSafeFileName("../\(idA).mp4"))
        #expect(!DownloadRules.isSafeFileName("\(idA).sh"))
    }

    @Test func oneTransferAtATime() {
        let list = [record(idA, state: .done), record(idB), record(idC)]
        #expect(DownloadRules.nextToStart(list)?.id == idB)
        #expect(DownloadRules.nextToStart([record(idA, state: .running), record(idB)]) == nil)
        #expect(DownloadRules.nextToStart([record(idA, state: .failed)]) == nil)
    }

    @Test func fitsCountsWhatOthersStillNeed() {
        let list = [record(idA, estimate: 3_000_000_000, bytes: 1_000_000_000), record(idB, state: .done, estimate: 9_000_000_000)]
        // 2 GB owed + 2 GB spare + 1 GB asked.
        #expect(DownloadRules.fits(1_000_000_000, free: 5_000_000_000, list: list))
        #expect(!DownloadRules.fits(1_000_000_001, free: 5_000_000_000, list: list))
    }

    @Test func estimates() {
        #expect(DownloadRules.estimate(kind: .original, fileBytes: 1234, seconds: 100, quality: .standard) == 1234)
        #expect(DownloadRules.estimate(kind: .converted, fileBytes: 1234, seconds: 100, quality: .standard) == Int64(100 * 4_192_000 / 8))
        #expect(DownloadRules.estimate(kind: .converted, fileBytes: nil, seconds: nil, quality: .high) == Int64(7200 * 10_192_000 / 8))
    }

    @Test func limitStopsARunawayConversion() {
        let entry = record(idA, estimate: 1_000_000_000)
        #expect(DownloadRules.limit(for: entry) == 2_000_000_000)
    }

    @Test func progressNeverReachesTheEndEarly() {
        var entry = record(idA, state: .running, estimate: 100, bytes: 500)
        #expect(entry.progress == 0.99)
        entry.total = 1000
        #expect(entry.progress == 0.5)
        entry.state = .done
        #expect(entry.progress == 1)
    }

    @Test func pendingProgressKeepsTheNewestPerItem() {
        var list: [PendingProgress] = []
        list = DownloadRules.queue(list, PendingProgress(id: idA, seconds: 10, finished: false))
        list = DownloadRules.queue(list, PendingProgress(id: idB, seconds: 20, finished: false))
        list = DownloadRules.queue(list, PendingProgress(id: idA, seconds: 30, finished: true))
        #expect(list.map(\.id) == [idB, idA])
        #expect(list.last?.seconds == 30)
    }

    @Test func finishedAndStartPosition() {
        #expect(DownloadRules.isFinished(seconds: 91, duration: 100))
        #expect(!DownloadRules.isFinished(seconds: 89, duration: 100))
        #expect(!DownloadRules.isFinished(seconds: 50, duration: nil))
        #expect(DownloadRules.startPosition(saved: 120, server: 60) == 120)
        #expect(DownloadRules.startPosition(saved: nil, server: 60) == 60)
    }

    @Test func toSaveSkipsSavedAndWatched() {
        let a = item(idA, kind: .episode, series: idC, season: 1, episode: 1)
        let b = item(idB, kind: .episode, series: idC, season: 1, episode: 2, played: true)
        #expect(DownloadRules.toSave([a, b], have: [], onlyUnwatched: true).map(\.id) == [idA])
        #expect(DownloadRules.toSave([a, b], have: [idA], onlyUnwatched: false).map(\.id) == [idB])
    }

    @Test func groupsGatherAShowsEpisodesInOrder() {
        let show = String(repeating: "d", count: 32)
        let e2 = record(idA, added: 30, of: item(idA, kind: .episode, series: show, season: 1, episode: 2))
        let e1 = record(idB, added: 10, of: item(idB, kind: .episode, series: show, season: 1, episode: 1))
        let film = record(idC, added: 20)
        let groups = DownloadRules.groups([film, e2, e1])
        #expect(groups.map(\.id) == ["show:\(show)", "item:\(idC)"])
        #expect(groups.first?.entries.map(\.id) == [idB, idA])
    }

    @Test func sizes() {
        #expect(DownloadRules.sizeText(1_850_000_000) == "1.9 GB")
        #expect(DownloadRules.sizeText(640_000_000) == "640 MB")
        #expect(DownloadRules.sizeText(10) == "1 MB")
    }
}

struct DownloadRecordTests {
    @Test func roundTrips() throws {
        var entry = record(idA, state: .done, bytes: 42)
        entry.position = 61
        let back = try JSONDecoder().decode(DownloadRecord.self, from: JSONEncoder().encode(entry))
        #expect(back == entry)
    }

    @Test func refusesAFileNameThatIsntItsOwn() throws {
        let entry = record(idA)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any])
        json["fileName"] = "\(idB).mp4"
        #expect(throws: (any Error).self) { try JSONDecoder().decode(DownloadRecord.self, from: JSONSerialization.data(withJSONObject: json)) }
        json["fileName"] = "../\(idA).mp4"
        #expect(throws: (any Error).self) { try JSONDecoder().decode(DownloadRecord.self, from: JSONSerialization.data(withJSONObject: json)) }
    }

    @Test func folderKeepsGoodEntriesAndDropsDamagedOnes() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let folder = try DownloadFolder(scope: "server/user", base: base)
        folder.writeRecords([record(idA), record(idB)])
        #expect(folder.readRecords().map(\.id) == [idA, idB])
        folder.writeCues([Cue(start: 1, end: 2, text: "Hi")], itemID: idA, index: 3)
        #expect(folder.readCues(itemID: idA, index: 3).map(\.text) == ["Hi"])
        #expect(folder.readCues(itemID: "../x", index: 3).isEmpty)
        #expect(!folder.url.lastPathComponent.contains("server"))
    }
}

struct CueTests {
    @Test func parsesVTTAndSRTTimings() {
        let file = "WEBVTT\n\n1\n00:00:01.000 --> 00:00:02.500 align:center\n<i>Hello</i> &amp; welcome\n\n00:03,000 --> 00:04,000\nSecond\nline\n\nbad --> line\nnope"
        let cues = Cues.parseVTT(file)
        #expect(cues.count == 2)
        #expect(cues[0].start == 1 && cues[0].end == 2.5)
        #expect(cues[0].text == "Hello & welcome")
        #expect(cues[1].text == "Second\nline")
    }

    @Test func dropsTagsAndCapsLines() {
        #expect(Cues.plain("{\\an8}Top\\Nline") == "Top\nline")
        #expect(Cues.plain("<font color=\"red\">x</font><br>y") == "x\ny")
        #expect(Cues.plain("&#0;&#x41;") == "A")
        #expect(Cues.plain((0..<10).map { "l\($0)" }.joined(separator: "\n")).split(separator: "\n").count == 6)
    }

    @Test func findsWhatShowsAtATime() {
        let cues = [Cue(start: 0, end: 5, text: "a"), Cue(start: 4, end: 6, text: "b"), Cue(start: 10, end: 11, text: "c")]
        #expect(Cues.text(cues, at: 4.5) == "a\nb")
        #expect(Cues.text(cues, at: 7) == nil)
        #expect(Cues.text(cues, at: 10) == "c")
    }

    @Test func refusesHugeTimes() {
        #expect(Cues.time("999:00:00.000") == nil)
        #expect(Cues.time("01:02.5") == 62.5)
    }
}

struct DownloadURLTests {
    private let server = URL(string: "http://192.168.1.5:8096")!

    @Test func originalUsesTheDownloadEndpointWithoutTheToken() throws {
        let url = try #require(LibraryClient.downloadURL(server: server, record: record(idA, kind: .original), deviceID: "dev"))
        #expect(url.path() == "/Items/\(idA)/Download")
        #expect(url.query()?.contains("mediaSourceId=v") == true)
        #expect(url.query()?.contains("api_key") == false)
    }

    @Test func conversionAsksForH264AndAAC() throws {
        let url = try #require(LibraryClient.downloadURL(server: server, record: record(idA, kind: .converted), deviceID: "dev"))
        #expect(url.path() == "/Videos/\(idA)/stream.mp4")
        let query = url.query() ?? ""
        for part in ["videoCodec=h264", "audioCodec=aac", "videoBitRate=4000000", "maxWidth=1280", "subtitleMethod=Drop"] {
            #expect(query.contains(part))
        }
        #expect(url.host() == "192.168.1.5" && url.port == 8096)
    }

    /// The first progress update crashed build 3: `written - (last ?? -.max)` overflowed.
    @Test func progressThrottleNeverOverflows() {
        #expect(DownloadTransfers.isWorthReporting(written: 1, last: nil))
        #expect(DownloadTransfers.isWorthReporting(written: .max, last: nil))
        #expect(!DownloadTransfers.isWorthReporting(written: 5_000_000, last: 2_000_000))
        #expect(DownloadTransfers.isWorthReporting(written: 6_000_000, last: 2_000_000))
        // A restarted transfer reports from zero again.
        #expect(DownloadTransfers.isWorthReporting(written: 10, last: 9_000_000))
    }

    @Test func transferDescriptionsAreChecked() {
        #expect(DownloadTransfers.parse("\(idA)/\(idA).mp4")?.id == idA)
        #expect(DownloadTransfers.parse("\(idA)/../x.mp4") == nil)
        #expect(DownloadTransfers.parse("a/b/c") == nil)
        #expect(DownloadTransfers.parse(nil) == nil)
    }

    @Test func rejectsTextResponses() {
        let page = HTTPURLResponse(url: server, mimeType: "text/html", expectedContentLength: 10, textEncodingName: nil)
        let video = HTTPURLResponse(url: server, mimeType: "video/mp4", expectedContentLength: 10, textEncodingName: nil)
        #expect(!DownloadTransfers.looksLikeVideo(page, bytes: 10))
        #expect(DownloadTransfers.looksLikeVideo(video, bytes: 10))
        #expect(!DownloadTransfers.looksLikeVideo(video, bytes: 0))
    }
}
