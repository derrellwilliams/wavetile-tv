import Foundation
import JellyfinKit
import Observation
import VideoLibrary

/// Home's shelves. Up Next and Recently Added come from the server (cached for the next launch);
/// the spotlight and New to You are worked out from the full movie list. Kids' things stay on
/// the Kids tab.
@Observable
final class HomeModel {
    private(set) var resumable: [VideoItem]
    private(set) var nextUp: [VideoItem]
    private(set) var latestMovies: [VideoItem]
    private(set) var latestShows: [VideoItem]
    private(set) var favorites: [VideoItem]
    private(set) var hasLoaded: Bool
    /// The last load failed and there's nothing on screen from an earlier one.
    private(set) var failed = false

    @ObservationIgnored private let store: LibraryStore
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(store: LibraryStore) {
        self.store = store
        let cache = store.cache
        resumable = cache.read(.resumable) ?? []
        nextUp = cache.read(.nextUp) ?? []
        latestMovies = cache.read(.latestMovies) ?? []
        latestShows = cache.read(.latestShows) ?? []
        favorites = cache.read(.favorites) ?? []
        hasLoaded = cache.read(.resumable) != nil
    }

    /// Stopped partway first, then next episodes; nothing taken off it here.
    var upNext: [VideoItem] {
        store.withoutKids(HomeShelves.upNext(store.current(resumable), store.current(nextUp)))
            .filter { !store.isDismissed($0) }
    }

    var spotlight: [VideoItem] { HomeShelves.spotlight(store.letterboxd.unseen(store.current(store.movies ?? []))) }

    var newToYou: [VideoItem] {
        let spotlit = Set(spotlight.map(\.id))
        return Array(HomeShelves.unwatchedMovies(store.letterboxd.unseen(store.current(store.movies ?? []))).filter { !spotlit.contains($0.id) }.prefix(HomeShelves.count))
    }

    var recentlyAdded: [VideoItem] {
        let mixed = (latestMovies + latestShows).sorted { ($0.added ?? .distantPast) > ($1.added ?? .distantPast) }
        return store.withoutKids(store.current(Array(mixed.prefix(HomeShelves.count))))
    }

    var favoriteItems: [VideoItem] {
        store.withoutKids(store.current(favorites)).filter(\.isFavorite)
    }

    var isEmpty: Bool { upNext.isEmpty && spotlight.isEmpty && newToYou.isEmpty && recentlyAdded.isEmpty }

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
        if store.isSample {
            try? await Task.sleep(for: .seconds(DebugFlags.sampleLoadSeconds))
            useSample()
            return
        }
        #endif
        let api = store.api
        async let library: Void = store.refresh()
        async let resumable = api.resumable()
        async let nextUp = api.nextUp()
        async let movies = api.recentlyAdded(.movie)
        async let shows = api.recentlyAdded(.series)
        async let favorites = try? api.favorites()
        do {
            let (resumable, nextUp, movies, shows) = try await (resumable, nextUp, movies, shows)
            (self.resumable, self.nextUp, latestMovies, latestShows) = (resumable, nextUp, movies, shows)
            let cache = store.cache
            if let favorites = await favorites {
                self.favorites = favorites
                cache.write(favorites, .favorites)
            }
            cache.write(resumable, .resumable)
            cache.write(nextUp, .nextUp)
            cache.write(movies, .latestMovies)
            cache.write(shows, .latestShows)
            hasLoaded = true
            failed = false
        } catch {
            // What's on screen stays; the offline notice says why it isn't newer.
            Log.library.error("Home didn't load: \(Log.publicText(error), privacy: .public)")
            failed = !hasLoaded && isEmpty
        }
        await library
    }

    #if DEBUG
    func useSample() {
        store.useSample()
        resumable = Array(Sample.items(.episode, "Episode", 100).prefix(3))
        nextUp = Array(Sample.items(.episode, "Episode", 110).suffix(3))
        latestMovies = Array((store.movies ?? []).prefix(8))
        latestShows = Array((store.shows ?? []).prefix(8))
        favorites = Array((store.movies ?? []).suffix(4))
        hasLoaded = true
    }
    #endif
}
