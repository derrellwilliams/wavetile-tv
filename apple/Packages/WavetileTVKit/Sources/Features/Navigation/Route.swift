import DesignSystem
import SwiftUI
import VideoDownloads
import VideoLibrary

/// Every browse destination, shared by the Home, Library, Kids and Search stacks.
enum Route: Hashable {
    case item(VideoItem)
    case person(Person)
    case section(LibrarySection)
}

enum LibrarySection: String, CaseIterable, Hashable {
    case movies, shows, collections, favorites

    var title: String { rawValue.capitalized }

    var glyph: Glyph {
        switch self {
        case .movies: .library
        case .shows: .shows
        case .collections: .collection
        case .favorites: .favorite
        }
    }
}

/// Pixel widths a little over what the widest iPhone draws at 3×.
enum ArtPixels {
    static let poster = 400, still = 840, hero = 1290, face = 240
}

/// What any screen can ask of the app: one object set up once by the tab view, so screens that
/// read it don't redraw whenever the tab view does (as closures in the environment would).
final class AppActions {
    /// Opens the profile and settings drawer.
    var openProfile: () -> Void = {}
    /// Shows a short message when an action fails.
    var showError: (String) -> Void = { _ in }
    /// Starts playing a movie or episode (from the start when `fromStart`).
    var play: (VideoItem, _ fromStart: Bool) -> Void = { _, _ in }

    nonisolated init() {}

    /// Does nothing: what screens see outside the tab view (previews).
    nonisolated static let none = AppActions()
}

extension EnvironmentValues {
    @Entry var actions = AppActions.none
}

/// A small check on a watched poster.
struct WatchedMark: View {
    @Environment(\.theme) private var theme
    let item: VideoItem

    var body: some View {
        if item.isPlayed, item.kind != .collection {
            Glyph.check.image
                .resizable()
                .frame(width: theme.artwork.pillIcon, height: theme.artwork.pillIcon)
                .foregroundStyle(theme.palette.background)
                .padding(theme.spacing.xs)
                .background(theme.palette.accent, in: .circle)
                .padding(theme.spacing.xs)
                .accessibilityLabel("Watched")
        }
    }
}

#if os(iOS)
extension View {
    /// Registers `Route` destinations. Call once, on a tab's root screen, inside its stack.
    func routeDestinations(path: Binding<NavigationPath>) -> some View {
        navigationDestination(for: Route.self) { route in
                switch route {
                case let .item(item): ItemDetailView(item: item)
                case let .person(person): PersonView(person: person)
                case let .section(section): SectionView(section: section)
                }
            }
    }
}

/// A poster or still that opens its page, with the long-press menu.
struct ItemLink: View {
    enum Shape { case poster, still }
    @Environment(LibraryStore.self) private var store
    @Environment(DownloadsStore.self) private var downloads
    let item: VideoItem
    var shape: Shape = .poster

    var body: some View {
        let item = store.current(item)
        NavigationLink(value: Route.item(item)) {
            switch shape {
            case .poster:
                PosterTile(title: item.title, detail: store.letterboxd.detail(item), artwork: store.artwork(item.poster ?? item.still, maxPixelWidth: ArtPixels.poster))
                    .overlay(alignment: .topTrailing) { WatchedMark(item: item) }
                    .overlay(alignment: .topLeading) { if available { DownloadedMark() } }
            case .still:
                StillTile(title: item.title, detail: store.letterboxd.detail(item), artwork: store.artwork(item.still ?? item.poster, maxPixelWidth: ArtPixels.still), progress: item.progress)
                    .overlay(alignment: .topLeading) { if available { DownloadedMark() } }
            }
        }
        .buttonStyle(.plain)
        .offlineDimmed(available: available)
        .itemMenu(item)
    }
}

extension ItemLink {
    /// Something of it plays offline: the film or episode, or one of the show's episodes.
    fileprivate var available: Bool {
        item.kind == .series ? downloads.records.contains { $0.isFinished && $0.item.seriesID == item.id } : downloads.isDownloaded(item.id)
    }
}

/// The download mark on artwork that plays offline: the tan check on a dark disc.
struct DownloadedMark: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Glyph.downloaded.image
            .resizable()
            .frame(width: theme.artwork.downloadMarkIcon, height: theme.artwork.downloadMarkIcon)
            .foregroundStyle(theme.palette.downloadMarkIcon)
            .frame(width: theme.artwork.downloadMark, height: theme.artwork.downloadMark)
            .background(theme.palette.downloadMark, in: .circle)
            .padding(theme.spacing.xs)
            .accessibilityLabel("Downloaded")
    }
}

extension View {
    /// The long-press menu: Play, Favorite, Watched, Remove from Up Next, Download.
    func itemMenu(_ item: VideoItem) -> some View {
        modifier(ItemMenu(item: item))
    }
}

private struct ItemMenu: ViewModifier {
    @Environment(LibraryStore.self) private var store
    @Environment(DownloadsStore.self) private var downloads
    @Environment(\.actions) private var actions
    let item: VideoItem

    func body(content: Content) -> some View {
        content.contextMenu {
            if item.isPlayable {
                Button(item.progress == nil ? "Play" : "Resume", glyph: .play) { actions.play(item, false) }
            }
            if item.kind != .season {
                Button(item.isFavorite ? "Remove from Favorites" : "Add to Favorites", glyph: item.isFavorite ? .favoriteFilled : .favorite) {
                    run { try await store.setFavorite(item, !item.isFavorite) }
                }
                .requiresServer()
            }
            if item.kind != .collection {
                Button(item.isPlayed ? "Mark as Unwatched" : "Mark as Watched", glyph: item.isPlayed ? .hideWatched : .watched) {
                    run { try await store.setPlayed(item, !item.isPlayed) }
                }
                .requiresServer()
            }
            if item.progress != nil {
                Button("Remove from Up Next", glyph: .close) {
                    run { try await store.clearProgress(item) }
                }
                .requiresServer()
            }
            downloadItems
        }
    }

    @ViewBuilder private var downloadItems: some View {
        if item.isPlayable {
            if let record = downloads.record(item.id) {
                Button(record.isFinished ? "Remove Download" : "Cancel Download", glyph: .trash, role: .destructive) { downloads.remove(item.id) }
            } else {
                Button("Download", glyph: .download) { download { try await downloads.download(item) } }
                    .requiresServer()
            }
        } else if item.kind == .series {
            Button("Download Unwatched Episodes", glyph: .download) { download { try await downloads.downloadUnwatched(seriesID: item.id) } }
                .requiresServer()
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        Task {
            do { try await work() } catch { actions.showError("Couldn’t reach your server. Try again in a moment.") }
        }
    }

    private func download(_ work: @escaping () async throws -> Void) {
        Task {
            do { try await work() } catch { actions.showError(error.localizedDescription) }
        }
    }
}
#endif
