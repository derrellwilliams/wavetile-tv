import AVFoundation
import AVKit
import Foundation
import Observation
import VideoDownloads
import VideoLibrary
import JellyfinKit
import VideoPlayback

/// The film or episode playing: asks the server how, runs Apple's player, reports progress,
/// offers Skip Intro and the next episode, and remembers where it stopped. Apple's player brings
/// scrubbing, Picture in Picture, AirPlay and the subtitle menu (text subtitles come in the
/// stream's manifest).
@Observable
final class PlayerModel {
    /// What's open in the player, nil when closed.
    private(set) var item: VideoItem?
    private(set) var plan: PlaybackPlan?
    /// Playing a download instead of a stream.
    private(set) var localFile: URL?
    private(set) var errorMessage: String?
    private(set) var isLoading = false
    /// Skip Intro / Credits, or Next Episode, for the player's contextual button.
    private(set) var contextualAction: ContextualAction? {
        didSet {
            if oldValue != contextualAction { presentation.setContextualAction(contextualAction) { [weak self] in self?.perform($0) } }
        }
    }
    /// Playing in Picture in Picture: the backdrop steps aside so the app can be used.
    private(set) var isInPictureInPicture = false
    /// Bumped when an episode follows on, so the player view swaps its item.
    private(set) var generation = 0

    @ObservationIgnored let player: AVPlayer
    @ObservationIgnored let presentation: PlayerPresentation
    @ObservationIgnored private let store: LibraryStore
    @ObservationIgnored private let downloads: DownloadsStore
    /// A download's saved subtitle, drawn over the video.
    @ObservationIgnored private var cues: [Cue] = []
    @ObservationIgnored private var localSubtitle: SubtitleTrack?
    @ObservationIgnored private var embeddedTracks: [SubtitleTrack] = []
    @ObservationIgnored private var captionObserver: Any?
    @ObservationIgnored private let choices = SubtitleChoices()
    @ObservationIgnored private var segments: [Segment] = []
    @ObservationIgnored private var next: VideoItem?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var lastReport = Date.distantPast
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// Called after the player closes, so shelves catch up.
    @ObservationIgnored var onClose: () -> Void = {}

    struct ContextualAction: Equatable {
        let title: String
        let kind: Kind
        enum Kind: Equatable { case skip(to: Double), nextEpisode }
    }

    init(store: LibraryStore, downloads: DownloadsStore) {
        self.store = store
        self.downloads = downloads
        let player = AVPlayer()
        self.player = player
        presentation = PlayerPresentation(player: player)
        player.allowsExternalPlayback = true
        player.preventsDisplaySleepDuringVideoPlayback = true
        presentation.onClose = { [weak self] in self?.close() }
        presentation.onPictureInPicture = { [weak self] in self?.isInPictureInPicture = $0 }
    }

    var isOpen: Bool { item != nil }

    /// There's something for Apple's player to show.
    var isReady: Bool { plan != nil || localFile != nil }

    /// Whether the full-screen backdrop is up.
    var showsBackdrop: Bool { isOpen && !isInPictureInPicture }

    /// Opens the player on a movie or episode, from where it was left unless `fromStart`.
    func play(_ item: VideoItem, fromStart: Bool, chapter: Double? = nil, stream: PlanOptions? = nil) {
        guard item.isPlayable else { return }
        stopCurrent()
        presentation.reset()
        isInPictureInPicture = false
        self.item = item
        errorMessage = nil
        start(item, at: chapter ?? (fromStart ? 0 : startSeconds(item)), options: stream)
    }

    /// Where it was left: on the server, or further on in a download watched offline.
    private func startSeconds(_ item: VideoItem) -> Double {
        DownloadRules.startPosition(saved: downloads.record(item.id)?.position, server: item.resumeSeconds.map(Double.init))
    }

    private func start(_ item: VideoItem, at seconds: Double, options extra: PlanOptions? = nil) {
        if extra == nil, let file = downloads.localFile(item.id) {
            return startLocal(item, file: file, at: seconds)
        }
        isLoading = true
        loadTask?.cancel()
        loadTask = Task {
            #if DEBUG
            if store.isSample {
                isLoading = false
                errorMessage = "The sample library has no video. Sign in to your server to play."
                return
            }
            #endif
            do {
                var options = extra ?? PlanOptions(maxBitrate: PlaybackSettings.maxBitrate)
                // A shelf's copy has no track list or chapters; the page's does.
                var item = item
                if extra == nil, item.subtitles.isEmpty || item.chapters.isEmpty, let full = try? await store.api.item(item.id) {
                    item = full
                }
                if extra == nil {
                    options.subtitleIndex = await startingSubtitle(for: item)
                }
                let plan = try await store.api.plan(itemID: item.id, options: options, deviceID: store.api.deviceID)
                guard !Task.isCancelled, self.item?.id == item.id else { return }
                let markers = await store.api.segments(itemID: item.id)
                let following = item.kind == .episode ? try? await store.api.episode(after: item) : nil
                guard !Task.isCancelled, self.item?.id == item.id else { return }
                self.plan = plan
                segments = markers
                next = following
                begin(plan.url, item: item, at: seconds)
                #if os(tvOS)
                presentation.setChapters(item.chapters, duration: plan.version.seconds)
                #endif
            } catch {
                guard !Task.isCancelled else { return }
                isLoading = false
                // Only the message: the error could hold an address.
                errorMessage = (error as? PlaybackError)?.errorDescription ?? "Couldn’t start playing. Check your connection and try again."
                Log.library.error("Playback didn't start: \(String(describing: type(of: error)), privacy: .public)")
            }
        }
    }

    /// The saved choice for this film (or its show's language), resolved against its tracks. Nil
    /// leaves it to the server's default, which only counts when it's a text track (a picture
    /// track would re-encode the video unasked).
    private func startingSubtitle(for item: VideoItem) async -> Int? {
        let tracks = item.subtitles
        let choice = choices.choice(for: item.id) ?? item.seriesID.flatMap(choices.choice(for:))
        if let resolved = choice?.resolve(in: tracks) { return resolved }
        return tracks.first { $0.isDefault && $0.isText }?.index ?? tracks.first { $0.isForced && $0.isText }?.index
    }

    /// A download can use native tracks or saved cues without a server. Skip markers
    /// and the next episode come from the server when it can be reached.
    private func startLocal(_ item: VideoItem, file: URL, at seconds: Double) {
        isLoading = true
        plan = nil
        localFile = file
        let record = downloads.record(item.id)
        let tracks = record?.subtitles ?? []
        let choice = choices.choice(for: item.id) ?? item.seriesID.flatMap(choices.choice(for:))
        if let record, record.kind == .original {
            embeddedTracks = record.item.subtitles.isEmpty ? tracks : record.item.subtitles
        } else { embeddedTracks = [] }
        localSubtitle = DownloadCaptions.selected(choice: choice, saved: tracks, original: embeddedTracks)
        cues = localSubtitle.map { downloads.cues(itemID: item.id, index: $0.index) } ?? []
        next = item.kind == .episode ? downloadedEpisode(after: item) : nil
        begin(file, item: item, at: seconds)
        loadTask?.cancel()
        loadTask = Task {
            guard Connectivity.shared.isOnline else { return }
            let segments = await store.api.segments(itemID: item.id)
            let following = item.kind == .episode && next == nil ? try? await store.api.episode(after: item) : nil
            guard !Task.isCancelled, self.item?.id == item.id else { return }
            self.segments = segments
            if next == nil { next = following }
        }
    }

    /// The saved episode after this one in its show, so a season plays on offline.
    private func downloadedEpisode(after episode: VideoItem) -> VideoItem? {
        guard let seriesID = episode.seriesID else { return nil }
        let order = { (item: VideoItem) in (item.season ?? 0, item.episode ?? 0) }
        return downloads.episodes(ofShow: seriesID).filter(\.isFinished).map(\.item)
            .filter { order($0) > order(episode) }
            .min { order($0) < order($1) }
    }

    private func begin(_ url: URL, item: VideoItem, at seconds: Double) {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo)
        #else
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        #endif
        try? AVAudioSession.sharedInstance().setActive(true)
        let asset = AVURLAsset(url: url)
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.externalMetadata = metadata(item)
        player.replaceCurrentItem(with: playerItem)
        statusObservation = playerItem.observe(\.status, options: [.initial, .new]) { [weak self] observed, _ in
            let status = observed.status
            Task { @MainActor [weak observed] in
                guard let observed, self?.player.currentItem === observed else { return }
                self?.statusChanged(status, item: item, at: seconds)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: playerItem, queue: .main) { [weak self, weak playerItem] _ in
            Task { @MainActor in
                guard let playerItem, self?.player.currentItem === playerItem else { return }
                self?.finished()
            }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 1), queue: .main) { [weak self] time in
            Task { @MainActor in self?.tick(time.seconds) }
        }
        if !cues.isEmpty {
            captionObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
                Task { @MainActor in self?.showCaption(at: time.seconds) }
            }
        }
        generation += 1
    }

    private func statusChanged(_ status: AVPlayerItem.Status, item: VideoItem, at seconds: Double) {
        switch status {
        case .readyToPlay:
            guard isLoading, let current = player.currentItem else { return }
            isLoading = false
            Task {
                guard player.currentItem === current else { return }
                if seconds > 0 { await player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .positiveInfinity) }
                guard player.currentItem === current else { return }
                await selectSubtitle()
                guard player.currentItem === current else { return }
                player.play()
                if let report = report(paused: false) { await store.api.reportStart(report) }
            }
        case .failed:
            if localFile != nil {
                isLoading = false
                errorMessage = "This download couldn’t play. Remove it and download it again."
                Log.library.error("Downloaded file failed to play")
            } else if plan?.method == .directPlay {
                // Direct play the device couldn't handle: once more, through the server.
                var options = PlanOptions(audioIndex: plan?.audioIndex, subtitleIndex: plan?.subtitleIndex, versionID: plan?.version.id, maxBitrate: PlaybackSettings.maxBitrate)
                options.noDirectPlay = true
                stopObserving()
                start(item, at: seconds, options: options)
            } else {
                isLoading = false
                errorMessage = "This couldn’t play. Try again, or pick another version on its page."
                Log.library.error("Player item failed")
            }
        default:
            break
        }
    }

    /// Turns on the manifest's subtitle that matches the one asked for, or none.
    private func selectSubtitle() async {
        guard let playerItem = player.currentItem,
              let group = try? await playerItem.asset.loadMediaSelectionGroup(for: .legible) else { return }
        guard player.currentItem === playerItem else { return }
        if localFile != nil {
            // Native tracks travel with the video in PiP and AirPlay. Keep the
            // local overlay for sidecars and ambiguous or unavailable tracks.
            if let track = localSubtitle, let index = DownloadCaptions.nativeIndex(
                track: track, original: embeddedTracks, languages: group.options.map { $0.extendedLanguageTag ?? $0.locale?.identifier }
            ) {
                playerItem.select(group.options[index], in: group)
                if let captionObserver { player.removeTimeObserver(captionObserver) }
                captionObserver = nil
                cues = []
                presentation.setCaption(nil)
            } else {
                playerItem.select(nil, in: group)
            }
            return
        }
        guard let index = plan?.subtitleIndex, let track = plan?.version.subtitles.first(where: { $0.index == index }), track.isText else {
            playerItem.select(nil, in: group)
            return
        }
        let options = group.options
        let byName = options.first { $0.displayName.localizedCaseInsensitiveContains(track.label.components(separatedBy: " · ")[0]) }
        let byLanguage = options.first { option in
            guard let code = track.language, let language = option.locale?.language.languageCode?.identifier else { return false }
            return Locale(identifier: code).language.languageCode?.identifier == language
        }
        playerItem.select(byName ?? byLanguage ?? options.first, in: group)
    }

    private func showCaption(at seconds: Double) {
        guard seconds.isFinite, !cues.isEmpty else { return }
        presentation.setCaption(Cues.text(cues, at: seconds))
    }

    private func tick(_ seconds: Double) {
        guard seconds.isFinite else { return }
        if let segment = Segment.active(segments, at: seconds) {
            if segment.kind == .outro, next != nil {
                contextualAction = ContextualAction(title: "Next Episode", kind: .nextEpisode)
            } else {
                contextualAction = ContextualAction(title: segment.skipLabel, kind: .skip(to: segment.end))
            }
        } else if contextualAction != nil {
            contextualAction = nil
        }
        if Date().timeIntervalSince(lastReport) >= 10, let report = report(paused: player.timeControlStatus == .paused) {
            lastReport = Date()
            Task { await store.api.reportProgress(report) }
        }
    }

    func perform(_ action: ContextualAction) {
        switch action.kind {
        case let .skip(to: seconds):
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        case .nextEpisode:
            playNext()
        }
    }

    private func finished() {
        if next != nil { playNext() } else { close() }
    }

    private func playNext() {
        guard let next else { return }
        stopCurrent()
        item = next
        start(next, at: 0)
    }

    /// Closes the player, telling the server where it stopped.
    func close() {
        guard item != nil else { return }
        stopCurrent()
        presentation.reset()
        item = nil
        plan = nil
        localFile = nil
        errorMessage = nil
        isLoading = false
        isInPictureInPicture = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        onClose()
    }

    private func stopCurrent() {
        loadTask?.cancel()
        if let item, localFile != nil, player.currentItem != nil {
            let seconds = player.currentTime().seconds
            let duration = player.currentItem?.duration.seconds
            let known = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? item.runTimeTicks.map { Double($0) / 10_000_000 }
            downloads.recordPosition(item, seconds: seconds, duration: known)
            store.recordProgress(item, seconds: seconds, duration: known)
        } else if let item, let report = report(paused: true) {
            let seconds = report.seconds
            let duration = plan?.version.seconds ?? item.runTimeTicks.map { Double($0) / 10_000_000 }
            store.recordProgress(item, seconds: seconds, duration: duration)
            let api = store.api
            Task { await api.reportStop(report) }
        }
        player.pause()
        stopObserving()
        player.replaceCurrentItem(with: nil)
        contextualAction = nil
        segments = []
        next = nil
        cues = []
        localSubtitle = nil
        embeddedTracks = []
        plan = nil
        localFile = nil
        presentation.setCaption(nil)
    }

    private func stopObserving() {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let captionObserver { player.removeTimeObserver(captionObserver) }
        captionObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        statusObservation = nil
    }

    private func report(paused: Bool) -> LibraryClient.Report? {
        guard let item, let plan, player.currentItem != nil else { return nil }
        let seconds = player.currentTime().seconds
        return LibraryClient.Report(itemID: item.id, plan: plan, seconds: seconds.isFinite ? seconds : 0, isPaused: paused)
    }

    /// Title and show for the player, Now Playing and AirPlay.
    private func metadata(_ item: VideoItem) -> [AVMetadataItem] {
        func entry(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let metadata = AVMutableMetadataItem()
            metadata.identifier = identifier
            metadata.value = value as NSString
            metadata.extendedLanguageTag = "und"
            return metadata
        }
        var list = [entry(.commonIdentifierTitle, item.name)]
        if item.kind == .episode, let show = item.seriesName {
            list.append(entry(.iTunesMetadataTrackSubTitle, [show, item.episodeCode].compactMap(\.self).joined(separator: " · ")))
        }
        if let overview = item.overview { list.append(entry(.commonIdentifierDescription, overview)) }
        return list
    }
}

/// How much the server may send. Below Original, it converts anything bigger.
enum PlaybackSettings {
    static let qualityKey = "playback.maxBitrate"
    static let original = 120_000_000
    static let qualities: [(title: String, bitrate: Int)] = [
        ("Original", original), ("20 Mbps", 20_000_000), ("8 Mbps", 8_000_000), ("4 Mbps", 4_000_000), ("2 Mbps", 2_000_000),
    ]

    static var maxBitrate: Int {
        let saved = UserDefaults.standard.integer(forKey: qualityKey)
        return qualities.contains { $0.bitrate == saved } ? saved : original
    }
}
