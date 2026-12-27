import Foundation
import Observation
import VideoLibrary

/// A movie, show, episode or collection page: the item in full and what goes under it.
@Observable
final class ItemDetailModel {
    /// What the page opened with, until the full item arrives.
    private(set) var item: VideoItem
    private(set) var seasons: [VideoItem] = []
    var selectedSeasonID: String? {
        didSet { if oldValue != selectedSeasonID { Task { await loadEpisodes() } } }
    }
    private(set) var episodes: [VideoItem] = []
    private(set) var similar: [VideoItem] = []
    /// A collection's movies and shows.
    private(set) var children: [VideoItem] = []
    /// A show's episode Play starts.
    private(set) var episodeToPlay: VideoItem?
    private(set) var isLoading = true
    private(set) var failed = false

    @ObservationIgnored private let store: LibraryStore

    init(item: VideoItem, store: LibraryStore) {
        self.item = item
        self.store = store
    }

    func load() async {
        #if DEBUG
        if store.isSample { return loadSample() }
        #endif
        let api = store.api
        // A season opens its show, on that season.
        let id = item.kind == .season ? item.seriesID ?? item.id : item.id
        async let full = api.item(id)
        let wantsSimilar = item.kind == .movie || item.kind == .series || item.kind == .season
        async let similar = wantsSimilar ? try? api.similar(to: id) : nil
        do {
            item = try await full
            failed = false
        } catch {
            failed = true
            Log.library.error("Item didn't load: \(Log.publicText(error), privacy: .public)")
        }
        self.similar = await similar ?? []
        switch item.kind {
        case .series:
            async let seasons = try? api.seasons(of: item.id)
            async let next = try? api.episodeToPlay(seriesID: item.id)
            self.seasons = await seasons ?? []
            episodeToPlay = await next
            let wanted = episodeToPlay?.seasonID
            selectedSeasonID = self.seasons.first { $0.id == wanted }?.id ?? self.seasons.first { ($0.season ?? 0) > 0 }?.id ?? self.seasons.first?.id
        case .collection:
            children = (try? await api.children(of: item.id)) ?? []
        default:
            break
        }
        isLoading = false
    }

    private func loadEpisodes() async {
        guard let seasonID = selectedSeasonID else { return episodes = [] }
        #if DEBUG
        if store.isSample { return episodes = Sample.items(.episode, "Episode", 500) }
        #endif
        let loaded = (try? await store.api.episodes(of: item.id, season: seasonID)) ?? []
        if seasonID == selectedSeasonID { episodes = loaded }
    }

    #if DEBUG
    private func loadSample() {
        similar = Array((store.movies ?? []).shuffled().prefix(8))
        if item.kind == .series {
            seasons = Sample.items(.season, "Season", 600, count: 3)
            selectedSeasonID = seasons.first?.id
            episodeToPlay = Sample.items(.episode, "Episode", 500).first
        }
        if item.kind == .collection { children = Array((store.movies ?? []).prefix(6)) }
        isLoading = false
    }
    #endif
}
