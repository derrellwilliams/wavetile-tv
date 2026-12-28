#if os(iOS)
import DesignSystem
import JellyfinKit
import SwiftUI
import VideoLibrary

/// Search: movies and shows from the cached library as you type, then the server's movies,
/// shows, episodes and people.
struct SearchView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    @Binding var path: NavigationPath
    let reselects: Int
    @State private var term = ""
    @State private var results: LibraryClient.SearchResults?
    @State private var searchFailed = false
    @State private var scrollPosition = ScrollPosition(edge: .top)

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: theme.grid.sectionSpace) {
                    OfflineNotice()
                    let query = trimmed
                    if query.isEmpty {
                        EmptyPrompt("Find a Movie or Show", message: "Search your library by title, or find an actor or director.")
                    } else {
                        let movies = results?.movies ?? local(store.movies, query)
                        let shows = results?.shows ?? local(store.shows, query)
                        shelf("Movies", movies)
                        shelf("Shows", shows)
                        if let episodes = results?.episodes, !episodes.isEmpty {
                            ShelfSection("Episodes", items: store.current(episodes), span: \.stillCover) { ItemLink(item: $0, shape: .still) }
                        }
                        if let people = results?.people, !people.isEmpty {
                            ShelfSection("People", items: people) { person in
                                NavigationLink(value: Route.person(person)) {
                                    PosterTile(title: person.name, artwork: store.artwork(person.art, maxPixelWidth: ArtPixels.poster))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        if results != nil || searchFailed, movies.isEmpty, shows.isEmpty, results?.isEmpty ?? true {
                            EmptyPrompt("No Results", message: searchFailed ? "Couldn’t reach your server, and nothing in your library matches." : "Nothing in your library matches “\(query)”.")
                        }
                    }
                }
                .padding(.top, theme.grid.headSpace)
                .padding(.bottom, theme.grid.tailSpace)
            }
            .onTabReselect(reselects, path: $path, scrollPosition: $scrollPosition)
            .scrollDismissesKeyboard(.immediately)
            .themedBackground()
            .animatesConnectivity()
            .navigationTitle("Search")
            .tabRootChrome()
            .searchable(text: $term, prompt: "Movies, shows and people")
            .autocorrectionDisabled()
            .routeDestinations(path: $path)
            .task(id: trimmed) { await search(trimmed) }
        }
    }

    private var trimmed: String { term.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder private func shelf(_ title: String, _ items: [VideoItem]) -> some View {
        if !items.isEmpty {
            ShelfSection(title, items: store.current(items)) { ItemLink(item: $0) }
        }
    }

    /// Titles containing every word typed, ignoring case and accents.
    private func local(_ items: [VideoItem]?, _ query: String) -> [VideoItem] {
        let words = query.split(separator: " ").map(String.init)
        return Array((items ?? []).filter { item in
            words.allSatisfy { item.name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }.prefix(24))
    }

    private func search(_ query: String) async {
        results = nil
        searchFailed = false
        guard query.count >= 2 else { return }
        // Waits for a pause in typing; a new letter cancels this.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        #if DEBUG
        if store.isSample { return }
        #endif
        do {
            let found = try await store.api.search(query)
            if !Task.isCancelled { results = found }
        } catch {
            if !Task.isCancelled { searchFailed = true }
        }
    }
}
#endif
