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

    /// Pixel widths a little over what the widest iPhone draws at 3×.
    private static let posterPixels = 400, stillPixels = 840

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: theme.grid.sectionSpace) {
                    OfflineNotice()
                    if model.failed {
                        EmptyPrompt("Couldn’t Load Your Library", message: "Pull down to try again.")
                    } else if model.hasLoaded, model.isEmpty {
                        EmptyPrompt("Nothing Here Yet", message: "Add movies or shows to your Jellyfin server to see them here.")
                    }
                    if !model.upNext.isEmpty {
                        ShelfSection("Up Next", items: model.upNext, span: \.stillCover) { item in
                            StillTile(title: item.title, detail: item.detail, artwork: library.artwork(item.still, maxPixelWidth: Self.stillPixels), progress: item.progress)
                        }
                    }
                    posters("Recently Added Movies", model.movies)
                    posters("Recently Added Shows", model.shows)
                }
                .padding(.top, theme.grid.headSpace)
                .padding(.bottom, theme.grid.tailSpace)
            }
            // Directly on the scroll view, ahead of the overlay.
            .onTabReselect(reselects, path: $path, scrollPosition: $scrollPosition) { refreshRequests += 1 }
            .overlay { if !model.hasLoaded, !model.failed { LoadingMark() } }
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
        }
        .task(id: scenePhase == .active) {
            if scenePhase == .active { await model.load() }
        }
    }

    @ViewBuilder private func posters(_ title: String, _ items: [VideoItem]) -> some View {
        if !items.isEmpty {
            ShelfSection(title, items: items) { item in
                PosterTile(title: item.title, detail: item.detail, artwork: library.artwork(item.poster, maxPixelWidth: Self.posterPixels))
            }
        }
    }
}

#if DEBUG
#Preview {
    RootView(app: .preview())
}
#endif
