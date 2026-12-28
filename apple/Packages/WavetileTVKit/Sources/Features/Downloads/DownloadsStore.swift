import DesignSystem
import Foundation
import JellyfinKit
import Observation
import VideoDownloads
import VideoLibrary

/// Films and episodes saved to the phone: the queue (one transfer at a time, so the server makes
/// one conversion at a time), the files, their subtitle cues, and progress watched offline that
/// waits for the server.
@Observable
final class DownloadsStore {
    private(set) var records: [DownloadRecord] = []
    /// Space left on the phone, when it says.
    private(set) var freeBytes: Int64?

    @ObservationIgnored let folder: DownloadFolder?
    @ObservationIgnored private let transfers: DownloadTransfers?
    @ObservationIgnored private let api: LibraryClient
    @ObservationIgnored private var pending: [PendingProgress]
    /// Automatic tries so far per item, this launch.
    @ObservationIgnored private var retries: [String: Int] = [:]
    @ObservationIgnored private var pumping = false
    /// A transfer was sent to another host: nothing starts again until the app is relaunched.
    @ObservationIgnored private var stoppedForSecurity = false
    #if DEBUG
    @ObservationIgnored var isSample = false
    #endif

    static let maxRetries = 3

    init(session: ServerSession, api: LibraryClient) {
        self.api = api
        let scope = "\(session.serverID)/\(session.userID)"
        let folder = try? DownloadFolder(scope: scope)
        self.folder = folder
        transfers = folder.map { DownloadTransfers(scope: scope, folder: $0.url) }
        pending = folder?.readPending() ?? []
        var records = folder?.readRecords() ?? []
        // A finished file that's gone (the system or a restore) goes back in the queue.
        for index in records.indices where records[index].isFinished && folder?.existingFile(records[index]) == nil {
            records[index].state = .queued
            records[index].bytes = 0
        }
        self.records = records
        freeBytes = folder?.freeBytes()
        transfers?.connect { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        folder?.removeStrays(keeping: records)
        Task { await reconnect() }
    }

    // MARK: Reading

    func record(_ id: String) -> DownloadRecord? {
        records.first { $0.id == id }
    }

    /// The saved file, ready to play.
    func localFile(_ id: String) -> URL? {
        record(id).flatMap { folder?.existingFile($0) }
    }

    func isDownloaded(_ id: String) -> Bool { record(id)?.isFinished == true }

    var groups: [DownloadGroup] { DownloadRules.groups(records) }

    var usedBytes: Int64 { records.reduce(0) { $0 + ($1.isFinished ? $1.bytes : 0) } }

    /// A show's saved episodes.
    func episodes(ofShow seriesID: String) -> [DownloadRecord] {
        records.filter { $0.item.seriesID == seriesID }
    }

    // MARK: Adding

    /// Queues a film or episode. Throws a message for the user when it can't be queued.
    func download(_ item: VideoItem) async throws {
        guard item.isPlayable, record(item.id) == nil else { return }
        guard !stoppedForSecurity else { throw DownloadsMessage("Downloads were stopped to protect your sign-in. Open the app again to restart them.") }
        #if DEBUG
        if isSample { throw DownloadsMessage("The sample library has nothing to download. Sign in to your server.") }
        #endif
        // A shelf's copy has no subtitle list; the full item does.
        let full = item.subtitles.isEmpty ? (try? await api.item(item.id)) ?? item : item
        var prepared: DownloadRecord
        do {
            prepared = try await api.prepareDownload(full, quality: DownloadSettings.quality, deviceID: api.deviceID)
        } catch let error as DownloadError {
            throw DownloadsMessage(error.errorDescription ?? "")
        } catch {
            throw DownloadsMessage("Your server didn’t answer. Try again when it can be reached.")
        }
        guard record(item.id) == nil else { return }
        freeBytes = folder?.freeBytes()
        if let free = freeBytes, !DownloadRules.fits(prepared.estimate, free: free, list: records) {
            throw DownloadsMessage(DownloadError.noRoom.errorDescription ?? "")
        }
        prepared.subtitles = []
        records.append(prepared)
        save()
        prefetchArtwork(full)
        await saveCues(full, versionID: prepared.versionID, tracks: full.subtitles.filter(\.isText))
        await pump()
    }

    /// Queues several episodes, skipping saved ones. Returns how many were added; throws only if
    /// none could be.
    @discardableResult
    func download(_ items: [VideoItem], onlyUnwatched: Bool) async throws -> Int {
        let wanted = DownloadRules.toSave(items, have: Set(records.map(\.id)), onlyUnwatched: onlyUnwatched)
        var added = 0
        for item in wanted {
            do {
                try await download(item)
                added += 1
            } catch {
                if added == 0 { throw error }
                break
            }
        }
        return added
    }

    /// Every unwatched episode of a show.
    @discardableResult
    func downloadUnwatched(seriesID: String) async throws -> Int {
        let episodes: [VideoItem]
        do { episodes = try await api.allEpisodes(seriesID: seriesID) } catch {
            throw DownloadsMessage("Your server didn’t answer. Try again when it can be reached.")
        }
        let added = try await download(episodes, onlyUnwatched: true)
        if added == 0 { throw DownloadsMessage("Every unwatched episode is already downloaded.") }
        return added
    }

    /// Cues are saved now, while the server can be reached, so subtitles work offline.
    private func saveCues(_ item: VideoItem, versionID: String, tracks: [SubtitleTrack]) async {
        var saved: [SubtitleTrack] = []
        for track in tracks.prefix(20) {
            guard let cues = try? await api.subtitleCues(itemID: item.id, versionID: versionID, index: track.index), !cues.isEmpty else { continue }
            folder?.writeCues(cues, itemID: item.id, index: track.index)
            saved.append(track)
        }
        update(item.id) { $0.subtitles = saved }
    }

    func addSubtitle(_ track: SubtitleTrack, to item: VideoItem) async -> Bool {
        guard track.isText, let version = record(item.id)?.versionID,
              let cues = try? await api.subtitleCues(itemID: item.id, versionID: version, index: track.index),
              !cues.isEmpty, let folder, record(item.id)?.versionID == version else { return false }
        folder.writeCues(cues, itemID: item.id, index: track.index)
        guard !folder.readCues(itemID: item.id, index: track.index).isEmpty else { return false }
        update(item.id) {
            $0.item = item
            $0.subtitles.removeAll { $0.index == track.index }
            $0.subtitles.append(track)
        }
        return true
    }

    private func prefetchArtwork(_ item: VideoItem) {
        let urls = [item.poster.flatMap { api.artworkURL($0, maxPixelWidth: ArtPixels.poster) },
                    item.still.flatMap { api.artworkURL($0, maxPixelWidth: ArtPixels.still) },
                    item.backdrop.flatMap { api.artworkURL($0, maxPixelWidth: ArtPixels.hero) }].compactMap(\.self)
        ImageCaching.prefetch(urls)
    }

    // MARK: Changing

    /// Cancels a transfer or deletes a saved film, file and cues with it.
    func remove(_ id: String) {
        guard let entry = record(id) else { return }
        records.removeAll { $0.id == id }
        save()
        folder?.remove(entry)
        retries[id] = nil
        if entry.state == .running {
            Task {
                await transfers?.cancel(id: id)
                await pump()
            }
        }
        freeBytes = folder?.freeBytes()
    }

    func remove(_ ids: [String]) {
        for id in ids { remove(id) }
    }

    func removeAll() {
        let all = records
        records = []
        save()
        Task { await transfers?.cancelAll() }
        for entry in all { folder?.remove(entry) }
        retries = [:]
        freeBytes = folder?.freeBytes()
    }

    /// A failed download, queued again.
    func retry(_ id: String) {
        retries[id] = nil
        update(id) {
            guard $0.state == .failed else { return }
            $0.state = .queued
            $0.note = nil
            $0.bytes = 0
        }
        Task { await pump() }
    }

    /// Back online, back in the app, or after a network change: start what's waiting and send
    /// progress made offline.
    func wake() async {
        freeBytes = folder?.freeBytes()
        await flushPending()
        await pump()
    }

    /// Security: the system carries a background transfer over to a new network, token and all.
    /// From a plain-HTTP server, a running transfer stops and waits for the server to prove
    /// itself again (`downloadRequest` asks before each start).
    func networkChanged(strict: Bool) async {
        guard strict, api.session.serverURL.scheme?.lowercased() == "http" else { return }
        guard let running = records.first(where: { $0.state == .running }) else { return }
        update(running.id) {
            $0.state = .queued
            $0.bytes = 0
        }
        await transfers?.cancel(id: running.id)
        await pump()
    }

    /// Sign-out: transfers stop and the files go.
    func signOut() {
        transfers?.invalidate()
        folder?.removeEverything()
        records = []
        pending = []
    }

    // MARK: Watching offline

    /// Where watching a saved film stopped: kept with it, and queued for the server.
    func recordPosition(_ item: VideoItem, seconds: Double, duration: Double?) {
        guard seconds.isFinite, seconds > 30, record(item.id) != nil else { return }
        let finished = DownloadRules.isFinished(seconds: seconds, duration: duration)
        update(item.id) { $0.position = finished ? nil : seconds }
        pending = DownloadRules.queue(pending, PendingProgress(id: item.id, seconds: seconds, finished: finished))
        folder?.writePending(pending)
        if finished, DownloadSettings.deleteWatched { remove(item.id) }
        Task { await flushPending() }
    }

    private func flushPending() async {
        #if DEBUG
        if isSample { return }
        #endif
        guard !pending.isEmpty, Connectivity.shared.isOnline else { return }
        for entry in pending {
            do {
                try await api.sendProgress(entry)
                pending.removeAll { $0 == entry }
            } catch {
                break
            }
        }
        folder?.writePending(pending)
    }

    // MARK: The queue

    /// After a relaunch: a transfer the system still runs stays running; others wait their turn.
    private func reconnect() async {
        let running = await transfers?.runningIDs() ?? []
        for entry in records where entry.state == .running && !running.contains(entry.id) {
            update(entry.id) {
                $0.state = .queued
                $0.bytes = 0
            }
        }
        await pump()
    }

    /// Starts the next transfer if none is moving.
    private func pump() async {
        guard !pumping, !stoppedForSecurity, let transfers else { return }
        pumping = true
        defer { pumping = false }
        while let next = DownloadRules.nextToStart(records) {
            guard Connectivity.shared.hasNetwork else { return }
            update(next.id) {
                $0.state = .running
                $0.note = nil
                $0.bytes = 0
            }
            guard let request = await api.downloadRequest(next, deviceID: api.deviceID) else {
                update(next.id) {
                    if $0.state == .running { $0.state = .queued }
                    $0.note = "Waiting for your server."
                }
                return
            }
            // Removed while the server was asked.
            guard record(next.id)?.state == .running else { continue }
            transfers.start(request, id: next.id, fileName: next.fileName, limit: DownloadRules.limit(for: next), cellular: DownloadSettings.cellular)
            return
        }
    }

    private func handle(_ event: DownloadTransfers.Event) {
        switch event {
        case let .progress(id, bytes, total):
            update(id) {
                guard $0.state == .running else { return }
                $0.bytes = bytes
                if total > 0 { $0.total = total }
            }
        case let .finished(id, bytes):
            guard record(id) != nil else {
                // Removed while it finished: don't leave the file behind.
                folder?.removeStrays(keeping: records)
                return
            }
            retries[id] = nil
            update(id) {
                $0.state = .done
                $0.bytes = bytes
                $0.total = bytes
                $0.note = nil
            }
            freeBytes = folder?.freeBytes()
            Task { await pump() }
        case let .failed(id, note, resumeData, retry):
            guard let entry = record(id), entry.state == .running else { return }
            let attempt = (retries[id] ?? 0) + 1
            retries[id] = attempt
            if retry, attempt <= Self.maxRetries {
                update(id) { $0.note = note }
                Task {
                    try? await Task.sleep(for: .seconds(pow(2, Double(attempt))))
                    guard record(id)?.state == .running, !stoppedForSecurity else { return }
                    if let resumeData, await api.mediaHeaders() != nil {
                        transfers?.resume(resumeData, id: id, fileName: entry.fileName, limit: DownloadRules.limit(for: entry))
                    } else {
                        update(id) {
                            $0.state = .queued
                            $0.bytes = 0
                        }
                        await pump()
                    }
                }
            } else {
                update(id) {
                    $0.state = .failed
                    $0.note = note
                }
                Task { await pump() }
            }
        case let .redirected(id):
            stoppedForSecurity = true
            Log.library.error("A download was redirected to another host; downloads stopped")
            Task { await transfers?.cancelAll() }
            for entry in records where entry.isUnderway || entry.id == id {
                update(entry.id) {
                    $0.state = .failed
                    $0.note = "Your server sent this download to another address, so downloads were stopped to protect your sign-in."
                }
            }
        case let .unauthorized(id):
            update(id) {
                $0.state = .failed
                $0.note = "Your server didn’t accept the sign-in. Sign in again, then retry."
            }
            Task { await api.checkAuthentication() }
        }
    }

    private func update(_ id: String, _ change: (inout DownloadRecord) -> Void) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        var entry = records[index]
        change(&entry)
        guard entry != records[index] else { return }
        let old = records[index]
        let worthSaving = entry.state != old.state || entry.subtitles != old.subtitles || entry.position != old.position || entry.note != old.note
        records[index] = entry
        // Progress alone isn't worth a disk write each time; the rest is.
        if worthSaving { save() }
    }

    private func save() {
        folder?.writeRecords(records)
    }

    /// Subtitle cues saved for a download.
    func cues(itemID: String, index: Int) -> [Cue] {
        folder?.readCues(itemID: itemID, index: index) ?? []
    }
}

/// A message for the user about a download.
struct DownloadsMessage: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// The download settings (Settings → Downloads).
enum DownloadSettings {
    static let qualityKey = "downloads.quality"
    static let cellularKey = "downloads.cellular"
    static let deleteWatchedKey = "downloads.deleteWatched"

    static var quality: DownloadQuality {
        UserDefaults.standard.string(forKey: qualityKey).flatMap(DownloadQuality.init) ?? .standard
    }

    /// Off by default: films are big.
    static var cellular: Bool { UserDefaults.standard.bool(forKey: cellularKey) }
    static var deleteWatched: Bool { UserDefaults.standard.bool(forKey: deleteWatchedKey) }
}
