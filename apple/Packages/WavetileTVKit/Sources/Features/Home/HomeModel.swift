import Foundation
import JellyfinKit
import Observation
import VideoLibrary

/// Home's shelves, straight from the server (the on-device cache comes with the browse screens).
@Observable
final class HomeModel {
    private(set) var upNext: [VideoItem] = []
    private(set) var movies: [VideoItem] = []
    private(set) var shows: [VideoItem] = []
    private(set) var hasLoaded = false
    /// The last load failed and there's nothing on screen from an earlier one.
    private(set) var failed = false

    @ObservationIgnored private let library: LibraryClient
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(library: LibraryClient) {
        self.library = library
    }

    #if DEBUG
    /// Stands in for the server in previews and with `-sampleLibrary`.
    @ObservationIgnored private var sample: (upNext: [VideoItem], movies: [VideoItem], shows: [VideoItem])?

    func useSample() {
        func items(_ kind: BaseItemKind, _ name: String, _ first: Int) -> [VideoItem] {
            (0..<8).compactMap { index in
                var dto = BaseItemDto()
                dto.id = String(format: "%032d", first + index)
                dto.type = kind
                dto.name = "\(name) \(index + 1)"
                dto.productionYear = 2026 - index
                if kind == .episode {
                    dto.seriesName = "Sample Show \(index + 1)"
                    dto.parentIndexNumber = 1
                    dto.indexNumber = index + 1
                    dto.userData = UserItemDataDto(key: "", playedPercentage: Double(80 - index * 10))
                }
                return VideoItem(dto)
            }
        }
        let library = (upNext: items(.episode, "Episode", 100), movies: items(.movie, "Sample Movie", 200), shows: items(.series, "Sample Show", 300))
        sample = library
        (upNext, movies, shows) = library
        hasLoaded = true
    }
    #endif

    var isEmpty: Bool { upNext.isEmpty && movies.isEmpty && shows.isEmpty }

    /// Callers share a load already in flight.
    func load() async {
        if let loading { return await loading.value }
        let task = Task { await fetch() }
        loading = task
        await task.value
        loading = nil
    }

    private func fetch() async {
        #if DEBUG
        if let sample {
            try? await Task.sleep(for: .seconds(DebugFlags.sampleLoadSeconds))
            (upNext, movies, shows) = sample
            hasLoaded = true
            return
        }
        #endif
        async let resumable = library.resumable()
        async let nextUp = library.nextUp()
        async let movies = library.recentlyAdded(.movie)
        async let shows = library.recentlyAdded(.series)
        do {
            let (resumable, nextUp, movies, shows) = try await (resumable, nextUp, movies, shows)
            upNext = Self.merge(resumable, nextUp)
            self.movies = movies
            self.shows = shows
            hasLoaded = true
            failed = false
        } catch {
            // What's on screen stays; the offline notice says why it isn't newer.
            Log.library.error("Home didn't load: \(Log.publicText(error), privacy: .public)")
            failed = isEmpty
        }
    }

    /// What was stopped partway first, then next episodes; each show once.
    static func merge(_ resumable: [VideoItem], _ nextUp: [VideoItem]) -> [VideoItem] {
        var seen = Set<String>()
        return (resumable + nextUp).filter { seen.insert($0.seriesID ?? $0.id).inserted }
    }
}
