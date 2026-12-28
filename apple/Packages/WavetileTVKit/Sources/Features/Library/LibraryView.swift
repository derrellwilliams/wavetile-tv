#if os(iOS)
import DesignSystem
import SwiftUI
import VideoLibrary

/// The Library tab: links to Movies, Shows, Collections and Favorites, then what was added last.
struct LibraryView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    @Binding var path: NavigationPath
    let reselects: Int
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var refreshRequests = 0

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    OfflineNotice(gap: theme.spacing.md)
                    ForEach(LibrarySection.allCases, id: \.self) { section in
                        NavigationLink(value: Route.section(section)) {
                            LinkRow(title: section.title, glyph: section.glyph)
                        }
                        .buttonStyle(.plain)
                    }
                    if store.refreshFailed, store.movies == nil {
                        EmptyPrompt("Couldn’t Load Your Library", message: "Pull down to try again.")
                    }
                    let recent = recentlyAdded
                    if !recent.isEmpty {
                        ShelfTitle("Recently Added")
                            .padding(.top, theme.grid.sectionSpace)
                            .padding(.bottom, theme.spacing.lg)
                        PosterGrid {
                            ForEach(recent) { ItemLink(item: $0) }
                        }
                    }
                }
                .padding(.horizontal, theme.spacing.screenInset)
                .padding(.bottom, theme.grid.tailSpace)
            }
            .onTabReselect(reselects, path: $path, scrollPosition: $scrollPosition) { refreshRequests += 1 }
            .themedBackground()
            .animatesConnectivity()
            .navigationTitle("Library")
            .tabRootChrome()
            .markRefreshable(trigger: refreshRequests) { await store.refresh() }
            .routeDestinations(path: $path)
        }
    }

    private var recentlyAdded: [VideoItem] {
        let all = (store.movies ?? []) + (store.shows ?? [])
        return store.current(Array(all.sorted { ($0.added ?? .distantPast) > ($1.added ?? .distantPast) }.prefix(12)))
    }
}

/// The Kids tab: kids' shows and movies and their Up Next, and nothing else. A show joins or
/// leaves from its page (More → Add to Kids).
struct KidsView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    let home: HomeModel
    @Binding var path: NavigationPath
    let reselects: Int
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var refreshRequests = 0

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: theme.grid.sectionSpace) {
                    OfflineNotice()
                    let upNext = store.onlyKids(HomeShelves.upNext(store.current(home.resumable), store.current(home.nextUp)))
                    if !upNext.isEmpty {
                        ShelfSection("Up Next", items: upNext, span: \.stillCover) { ItemLink(item: $0, shape: .still) }
                    }
                    let shows = store.current(store.shows ?? []).filter(store.kids.isKids)
                    if !shows.isEmpty { grid("Shows", shows) }
                    let movies = store.current(store.movies ?? []).filter(store.kids.isKids)
                    if !movies.isEmpty { grid("Movies", movies) }
                    if store.shows != nil, shows.isEmpty, movies.isEmpty {
                        EmptyPrompt("No Kids’ Shows Yet", message: "Shows rated TV-Y or TV-Y7, or listed as Children or Kids on your server, show up here. To add one, open it and choose More → Add to Kids.")
                    }
                }
                .padding(.top, theme.grid.headSpace)
                .padding(.bottom, theme.grid.tailSpace)
            }
            .onTabReselect(reselects, path: $path, scrollPosition: $scrollPosition) { refreshRequests += 1 }
            .overlay { if store.shows == nil { LoadingMark() } }
            .themedBackground()
            .animatesConnectivity()
            .navigationTitle("Kids")
            .tabRootChrome()
            .markRefreshable(trigger: refreshRequests) { await home.load() }
            .routeDestinations(path: $path)
        }
    }

    private func grid(_ title: String, _ items: [VideoItem]) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.lg) {
            ShelfTitle(title)
            PosterGrid {
                ForEach(items) { ItemLink(item: $0) }
            }
        }
        .padding(.horizontal, theme.spacing.screenInset)
    }
}
#endif
