#if os(iOS)
import DesignSystem
import SwiftUI
import VideoDownloads
import VideoLibrary
import VideoPlayback

/// A movie, show, episode or collection: the backdrop edge to edge, the title block and Play,
/// then the overview, seasons and episodes, cast and similar titles.
struct ItemDetailView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    @Environment(DownloadsStore.self) private var downloads
    @Environment(\.actions) private var actions
    @Environment(PlayerModel.self) private var player
    @State private var subtitleTools = false
    @State private var streaming = false
    @State private var pendingStream: PlanOptions?
    @State private var model: ItemDetailModel?
    let item: VideoItem

    var body: some View {
        let model = model ?? ItemDetailModel(item: item, store: store)
        let item = store.current(model.item)
        DetailSpread {
            DetailHero(artwork: store.artwork(item.backdrop ?? item.still ?? item.poster, maxPixelWidth: ArtPixels.hero)) {
                DetailHeader(item.name, metadata: store.letterboxd.facts(item).joined(separator: " · "), compact: item.kind == .episode) {
                    if item.kind == .episode, let seriesName = item.seriesName {
                        showLink(seriesName, item: item)
                    }
                }
                playButtons(item, model: model)
                if item.isPlayable { SubtitleMenu(item: item).id(item.subtitles).id(subtitleTools) }
            }
        } rest: {
            if let overview = item.overview {
                ExpandableText(overview)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, theme.spacing.screenInset)
            }
            if !item.genres.isEmpty {
                Text(item.genres.prefix(4).joined(separator: " · "))
                    .textStyle(.itemMetadata)
                    .foregroundStyle(theme.palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, theme.spacing.screenInset)
            }
            if model.failed, model.item.overview == nil {
                EmptyPrompt("Couldn’t Load the Details", message: "What's here is from your library. Pull down on Home to try again.")
            }
            if item.kind == .series { SeasonSection(model: model) }
            if item.kind == .collection, !model.children.isEmpty {
                PosterGrid {
                    ForEach(model.children) { ItemLink(item: $0) }
                }
                .padding(.horizontal, theme.spacing.screenInset)
            }
            if !item.people.isEmpty {
                ShelfSection("Cast and Crew", items: item.people) { person in
                    NavigationLink(value: Route.person(person)) {
                        PosterTile(title: person.name, detail: person.role.isEmpty ? nil : person.role, artwork: store.artwork(person.art, maxPixelWidth: ArtPixels.poster))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, theme.spacing.lg)
            }
            if !model.similar.isEmpty {
                ShelfSection("More Like This", items: model.similar) { ItemLink(item: $0) }
                    .padding(.top, theme.spacing.lg)
            }
            if model.isLoading { LoadingMark().padding(theme.grid.sectionSpace) }
        }
        .detailPageChrome(bleedsWhenWide: false)
        .detailBarButtons {
            if item.isPlayable {
                DownloadBarButton(item: item)
            }
            if item.kind != .season {
                Button { toggle { try await store.setFavorite(item, !item.isFavorite) } } label: {
                    TintedBarIcon(item.isFavorite ? "Remove from Favorites" : "Add to Favorites", glyph: item.isFavorite ? .favoriteFilled : .favorite)
                }
                .accessibilityLabel(item.isFavorite ? "Remove from Favorites" : "Add to Favorites")
                .requiresServer()
            }
            if item.kind != .collection {
                Button { toggle { try await store.setPlayed(item, !item.isPlayed) } } label: {
                    TintedBarIcon(item.isPlayed ? "Mark as Unwatched" : "Mark as Watched", glyph: item.isPlayed ? .hideWatched : .watched)
                }
                .accessibilityLabel(item.isPlayed ? "Mark as Unwatched" : "Mark as Watched")
                .requiresServer()
            }
            if item.isPlayable || item.kind == .series || item.progress != nil {
                moreMenu(item, model: model)
            }
        }
        .sheet(isPresented: $subtitleTools) { SubtitleTools(item: item, model: model) }
        .sheet(isPresented: $streaming, onDismiss: {
            guard let pendingStream else { return }
            self.pendingStream = nil
            player.play(item, fromStart: false, stream: pendingStream)
        }) {
            StreamingOptions(item: item) { pendingStream = $0 }
        }
        .task {
            store.letterboxd.prioritize(item)
            if self.model == nil { self.model = model }
            await model.load()
        }
    }

    @ViewBuilder private func showLink(_ name: String, item: VideoItem) -> some View {
        if let seriesID = item.seriesID, let show = store.shows?.first(where: { $0.id == seriesID }) {
            NavigationLink(value: Route.item(show)) { DetailSubtitle(name, compact: true) }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the show")
        } else {
            DetailSubtitle(name, compact: true)
        }
    }

    /// Play (or Resume, with how far through), and Restart beside it when partway.
    @ViewBuilder private func playButtons(_ item: VideoItem, model: ItemDetailModel) -> some View {
        let target: VideoItem? = item.kind == .series ? model.episodeToPlay.map(store.current) : item.isPlayable ? item : nil
        if let target {
            HStack(spacing: theme.spacing.md) {
                PrimaryButton(playTitle(target, show: item.kind == .series), glyph: .play, progress: target.progress) { actions.play(target, false) }
                if target.progress != nil {
                    PrimaryButton("Restart", glyph: .skipBack) { actions.play(target, true) }
                }
            }
            .padding(.horizontal, theme.spacing.screenInset)
        }
    }

    private func playTitle(_ target: VideoItem, show: Bool) -> LocalizedStringKey {
        if let resume = target.resumeSeconds, let ticks = target.runTimeTicks {
            let left = max(0, ticks / 10_000_000 - resume) / 60
            return "\(VideoItem.runtime(max(1, left))) left"
        }
        if show, let code = target.episodeCode { return "Play \(code)" }
        return "Play"
    }

    private func moreMenu(_ item: VideoItem, model: ItemDetailModel) -> some View {
        Menu {
            if item.isPlayable {
                Button("Subtitle Options") { subtitleTools = true }
                Button("Stream from Server") { streaming = true }
                    .requiresServer()
                let chapters = item.chapters.isEmpty ? downloads.record(item.id)?.item.chapters ?? [] : item.chapters
                if !chapters.isEmpty {
                    Menu("Play from Chapter") {
                        ForEach(chapters, id: \.start) { chapter in
                            Button(chapter.name) { player.play(item, fromStart: true, chapter: chapter.start) }
                        }
                    }
                }
            }
            if item.kind == .series {
                let isKids = store.kids.isKids(item)
                Button(isKids ? "Remove from Kids" : "Add to Kids", glyph: .kids) { store.kids.set(item, kids: !isKids) }
                Section("Download") {
                    if !model.episodes.isEmpty {
                        let season = model.seasons.first { $0.id == model.selectedSeasonID }?.name ?? "Season"
                        Button("Download \(season)", glyph: .download) {
                            download { _ = try await downloads.download(model.episodes, onlyUnwatched: false) }
                        }
                        .requiresServer()
                    }
                    Button("Download Unwatched Episodes", glyph: .download) {
                        download { _ = try await downloads.downloadUnwatched(seriesID: item.id) }
                    }
                    .requiresServer()
                    let saved = downloads.episodes(ofShow: item.id)
                    if !saved.isEmpty {
                        Button("Remove \(saved.count) Downloaded", glyph: .trash, role: .destructive) { downloads.remove(saved.map(\.id)) }
                    }
                }
            }
            if item.progress != nil {
                Button("Remove from Up Next", glyph: .close) { toggle { try await store.clearProgress(item) } }
                    .requiresServer()
            }
        } label: {
            TintedBarIcon("More", glyph: .more)
        }
        .accessibilityLabel("More")
    }

    private func download(_ work: @escaping () async throws -> Void) {
        Task {
            do { try await work() } catch { actions.showError(error.localizedDescription) }
        }
    }

    private func toggle(_ work: @escaping () async throws -> Void) {
        Task {
            do { try await work() } catch { actions.showError("Couldn’t reach your server. Try again in a moment.") }
        }
    }
}

/// A show's seasons (a menu when there's more than one) and the chosen season's episodes.
private struct SeasonSection: View {
    @Environment(\.theme) private var theme
    @Bindable var model: ItemDetailModel

    var body: some View {
        if !model.seasons.isEmpty {
            VStack(alignment: .leading, spacing: theme.spacing.lg) {
                if model.seasons.count > 1 {
                    Menu {
                        Picker("Season", selection: $model.selectedSeasonID) {
                            ForEach(model.seasons) { Text($0.name).tag(Optional($0.id)) }
                        }
                    } label: {
                        HStack(spacing: theme.spacing.xs) {
                            ShelfTitle(selectedName)
                            Glyph.dismiss.image.foregroundStyle(theme.palette.accent)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Season: \(selectedName)")
                } else {
                    ShelfTitle(selectedName)
                }
                LazyVStack(alignment: .leading, spacing: theme.grid.gutter) {
                    ForEach(model.episodes) { EpisodeRow(episode: $0) }
                }
            }
            .padding(.horizontal, theme.spacing.screenInset)
            .padding(.top, theme.spacing.lg)
        }
    }

    private var selectedName: String {
        model.seasons.first { $0.id == model.selectedSeasonID }?.name ?? "Episodes"
    }
}

/// An episode in a season: its still and number, name and overview. A tap plays it.
struct EpisodeRow: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    @Environment(DownloadsStore.self) private var downloads
    @Environment(\.actions) private var actions
    let episode: VideoItem

    var body: some View {
        let episode = store.current(episode)
        Button { actions.play(episode, false) } label: {
            HStack(alignment: .top, spacing: theme.grid.gutter) {
                StillTile(title: "", artwork: store.artwork(episode.still, maxPixelWidth: ArtPixels.still), progress: episode.progress)
                    .gridSpan(theme.grid.largeCover)
                    .overlay(alignment: .topTrailing) { WatchedMark(item: episode) }
                VStack(alignment: .leading, spacing: theme.spacing.xs) {
                    Text(episode.name)
                        .textStyle(.itemTitle)
                        .foregroundStyle(theme.palette.textPrimary)
                        .lineLimit(2)
                    HStack(alignment: .center, spacing: theme.spacing.xs) {
                        Text([episode.episodeCode, episode.minutes.map(VideoItem.runtime)].compactMap(\.self).joined(separator: " · "))
                            .textStyle(.itemMetadata)
                            .foregroundStyle(theme.palette.textSecondary)
                        if let record = downloads.record(episode.id) {
                            DownloadIcon(state: DownloadIndicator(record), size: theme.artwork.rowStatusIcon)
                                .foregroundStyle(theme.palette.accent)
                                .accessibilityLabel(DownloadStatus.title(record))
                        }
                    }
                    if let overview = episode.overview {
                        Text(overview)
                            .textStyle(.caption)
                            .foregroundStyle(theme.palette.textSecondary)
                            .lineLimit(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .itemMenu(episode)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Plays the episode")
    }
}
#endif
