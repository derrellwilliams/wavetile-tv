#if os(iOS)
import DesignSystem
import SwiftUI
import VideoLibrary

struct HomeView: View {
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(LibraryStore.self) private var library
    let model: HomeModel
    @Binding var path: NavigationPath
    /// Bumped when Home's tab is tapped again: up to the top, then a refresh.
    let reselects: Int
    @State private var scrollPosition = ScrollPosition(edge: .top)
    /// Bumped to pull down and refresh as if the user had pulled.
    @State private var refreshRequests = 0

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: theme.grid.sectionSpace) {
                    OfflineNotice()
                    if model.failed {
                        EmptyPrompt("Couldn’t Load Your Library", message: "Pull down to try again.")
                    } else if model.hasLoaded, model.isEmpty, library.movies != nil {
                        EmptyPrompt("Nothing Here Yet", message: "Add movies or shows to your Jellyfin server to see them here.")
                    }
                    let spotlight = model.spotlight
                    if !spotlight.isEmpty { Spotlight(items: spotlight) }
                    let upNext = model.upNext
                    if !upNext.isEmpty {
                        ShelfSection("Up Next", items: upNext, span: \.stillCover) { ItemLink(item: $0, shape: .still) }
                    }
                    posters("New to You", model.newToYou)
                    posters("Recently Added", model.recentlyAdded)
                    posters("Favorites", model.favoriteItems)
                }
                .padding(.top, theme.grid.headSpace)
                .padding(.bottom, theme.grid.tailSpace)
            }
            // Directly on the scroll view, ahead of the overlay.
            .onTabReselect(reselects, path: $path, scrollPosition: $scrollPosition) { refreshRequests += 1 }
            .overlay { if !model.hasLoaded, !model.failed, model.isEmpty { LoadingMark() } }
            .themedBackground()
            .animatesConnectivity()
            // No title on screen: the cube in the bar is Home's header. The title is for VoiceOver.
            .navigationTitle("Home")
            .toolbarTitleDisplayMode(.inline)
            .tabRootChrome(showsMark: true, onMarkTap: {
                withAnimation(theme.motion.smooth) { scrollPosition.scrollTo(edge: .top) }
            })
            // Outside the chrome, so the cube in the bar finds this screen's pull.
            .markRefreshable(trigger: refreshRequests) { await model.load() }
            .routeDestinations(path: $path)
        }
        .task(id: scenePhase == .active) {
            if scenePhase == .active { await model.load() }
        }
    }

    @ViewBuilder private func posters(_ title: String, _ items: [VideoItem]) -> some View {
        if !items.isEmpty {
            ShelfSection(title, items: items) { ItemLink(item: $0) }
        }
    }
}

/// The best-rated movies not yet watched, as wide backdrops that page sideways.
private struct Spotlight: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var library
    let items: [VideoItem]

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: theme.grid.gutter) {
                ForEach(items) { item in
                    NavigationLink(value: Route.item(item)) {
                        VStack(alignment: .leading, spacing: theme.spacing.sm) {
                            ArtworkView(library.artwork(item.backdrop, maxPixelWidth: ArtPixels.hero), ratio: theme.artwork.stillRatio)
                            Text(item.name)
                                .textStyle(.sectionHeader)
                                .foregroundStyle(theme.palette.textPrimary)
                                .lineLimit(1)
                            Text(library.letterboxd.facts(item).joined(separator: " · "))
                                .textStyle(.itemMetadata)
                                .foregroundStyle(theme.palette.textSecondary)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                    .itemMenu(item)
                    .containerRelativeFrame(.horizontal) { width, _ in width - 2 * theme.spacing.screenInset }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, theme.spacing.screenInset, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }
}

#if DEBUG
#Preview {
    RootView(app: .preview())
}
#endif
#endif
