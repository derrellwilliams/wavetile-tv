#if os(tvOS)
import DesignSystem
import JellyfinKit
import SwiftUI
import VideoLibrary

// MARK: Library

/// Movies or Shows as a poster grid, sorted and filtered on the Apple TV from the whole list.
/// Shares the iPhone's saved choice key, so each device remembers its own.
struct TVLibraryView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    let section: LibrarySection
    @State private var arrangement: LibraryArrangement

    init(section: LibrarySection) {
        self.section = section
        _arrangement = State(initialValue: Self.saved(section))
    }

    var body: some View {
        let current = store.current(source ?? [])
        let items = section == .movies ? store.letterboxd.arrange(current, using: arrangement) : arrangement.apply(to: current)
        ScrollView {
            VStack(alignment: .leading, spacing: theme.tv.cardGap) {
                HStack(spacing: theme.spacing.lg) {
                    Text(section.title).textStyle(.largeTitle)
                    Spacer()
                    Menu {
                        Picker("Sort", selection: $arrangement.sort) {
                            ForEach(LibraryArrangement.Sort.allCases.filter { section == .movies || ![.letterboxd, .personal, .watchedDate].contains($0) }, id: \.self) { Text($0.title).tag($0) }
                        }
                    } label: {
                        Label("Sort: \(arrangement.sort.title)", glyph: .sort)
                    }
                    .buttonStyle(.tvTinted)
                    Menu {
                        Picker("Show", selection: $arrangement.seen) {
                            ForEach(LibraryArrangement.Seen.allCases.filter { section == .movies || $0 != .watchlist }, id: \.self) { Text($0.title).tag($0) }
                        }
                        Toggle("Favorites Only", isOn: $arrangement.favoritesOnly)
                    } label: {
                        Label(arrangement.seen.title, glyph: .watched)
                    }
                    .buttonStyle(.tvTinted)
                }
                .padding(.horizontal, theme.spacing.screenInset)
                .focusSection()
                TVPosterGrid(items: items)
            }
            .padding(.bottom, theme.tv.shelfGap)
        }
        .overlay {
            if source == nil {
                LoadingMark(size: theme.tv.mark)
            } else if items.isEmpty {
                TVEmptyState("Nothing Here", message: arrangement.isFiltered(from: base) ? "Nothing matches these filters." : "Nothing in your library yet.")
            }
        }
        .onChange(of: arrangement) { UserDefaults.standard.set(try? JSONEncoder().encode(arrangement), forKey: Self.key(section)) }
        .task { await store.refresh() }
    }

    private var base: LibraryArrangement { section == .movies ? .movies : .shows }

    /// Shows leave kids' shows to the Kids tab, as on the iPhone.
    private var source: [VideoItem]? {
        switch section {
        case .movies: store.movies
        case .shows: store.shows.map(store.withoutKids)
        case .collections: store.collections
        case .favorites: nil
        }
    }

    private static func key(_ section: LibrarySection) -> String { "arrangement.\(section.rawValue)" }

    private static func saved(_ section: LibrarySection) -> LibraryArrangement {
        UserDefaults.standard.data(forKey: key(section)).flatMap { try? JSONDecoder().decode(LibraryArrangement.self, from: $0) }
            ?? (section == .movies ? .movies : .shows)
    }
}

// MARK: Detail

/// A movie, show, episode or collection: the backdrop with Play and the item's facts, then
/// seasons and episodes, cast and more like it.
struct TVDetailView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    @Environment(\.actions) private var actions
    @State private var subtitleTools = false
    @State private var model: ItemDetailModel?
    let item: VideoItem

    var body: some View {
        let model = model
        let item = store.current(model?.item ?? item)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: theme.tv.shelfGap) {
                header(item, model: model)
                if let model {
                    if item.kind == .series { seasons(model) }
                    if item.kind == .collection {
                        TVPosterGrid(items: store.current(model.children))
                    }
                    TVShelf("Cast and Crew", items: item.people) { TVPersonCard(person: $0) }
                    TVShelf("More Like This", items: store.current(model.similar)) { TVCard(item: $0) }
                }
            }
            .padding(.bottom, theme.tv.shelfGap)
        }
        .ignoresSafeArea(edges: .top)
        .sheet(isPresented: $subtitleTools) { SubtitleTools(item: item, model: model) }
        .task {
            store.letterboxd.prioritize(item)
            if model == nil {
                let created = ItemDetailModel(item: item, store: store)
                self.model = created
                await created.load()
            }
        }
    }

    private func header(_ item: VideoItem, model: ItemDetailModel?) -> some View {
        ZStack(alignment: .bottomLeading) {
            TVBackdrop(item: item)
            VStack(alignment: .leading, spacing: theme.spacing.md) {
                if item.kind == .episode, let show = item.seriesName {
                    Text([show, item.episodeCode].compactMap(\.self).joined(separator: " · "))
                        .textStyle(.lead)
                        .foregroundStyle(theme.palette.textSecondary)
                }
                Text(item.name).textStyle(.largeTitle).lineLimit(2)
                TVFacts(item: item)
                if let overview = item.overview {
                    Text(overview)
                        .textStyle(.body)
                        .foregroundStyle(theme.palette.textSecondary)
                        .lineLimit(4)
                }
                buttons(item, model: model)
                    .padding(.top, theme.spacing.sm)
            }
            .frame(maxWidth: theme.tv.measure, alignment: .leading)
            .padding(.horizontal, theme.spacing.screenInset)
            .padding(.bottom, theme.spacing.lg)
        }
        .frame(minHeight: theme.tv.hero)
    }

    private func buttons(_ item: VideoItem, model: ItemDetailModel?) -> some View {
        HStack(spacing: theme.spacing.lg) {
            if item.isPlayable {
                Button(item.progress == nil ? "Play" : "Resume", glyph: .play) { actions.play(item, false) }
                    .buttonStyle(.tvTinted)
                if item.progress != nil {
                    Button("Restart", glyph: .skipBack) { actions.play(item, true) }
                        .buttonStyle(.tvTinted)
                }
                Button("Subtitles") { subtitleTools = true }.buttonStyle(.tvTinted)
            } else if item.kind == .series, let next = model?.episodeToPlay.map(store.current) {
                Button(playTitle(next), glyph: .play) { actions.play(next, false) }
                    .buttonStyle(.tvTinted)
            }
            if item.kind != .season {
                Button(item.isFavorite ? "Favorite" : "Add to Favorites", glyph: item.isFavorite ? .favoriteFilled : .favorite) {
                    run { try await store.setFavorite(item, !item.isFavorite) }
                }
                .buttonStyle(.tvTinted)
            }
            if item.kind != .collection {
                Button(item.isPlayed ? "Watched" : "Mark as Watched", glyph: item.isPlayed ? .check : .watched) {
                    run { try await store.setPlayed(item, !item.isPlayed) }
                }
                .buttonStyle(.tvTinted)
            }
            if item.kind == .series {
                let isKids = store.kids.isKids(item)
                Button(isKids ? "Remove from Kids" : "Add to Kids", glyph: .kids) { store.kids.set(item, kids: !isKids) }
                    .buttonStyle(.tvTinted)
            }
        }
        .focusSection()
    }

    private func playTitle(_ episode: VideoItem) -> String {
        let verb = episode.progress == nil ? "Play" : "Resume"
        return [verb, episode.episodeCode].compactMap(\.self).joined(separator: " ")
    }

    @ViewBuilder private func seasons(_ model: ItemDetailModel) -> some View {
        if model.seasons.count > 1 {
            ScrollView(.horizontal) {
                HStack(spacing: theme.spacing.lg) {
                    ForEach(model.seasons) { season in
                        Button(season.name) { model.selectedSeasonID = season.id }
                            .buttonStyle(TVSeasonButtonStyle(isSelected: season.id == model.selectedSeasonID))
                    }
                }
                .padding(.horizontal, theme.spacing.screenInset)
                .padding(.vertical, theme.spacing.sm)
            }
            .scrollClipDisabled()
            .focusSection()
        }
        TVShelf(model.seasons.first { $0.id == model.selectedSeasonID }?.name ?? "Episodes", items: store.current(model.episodes)) {
            TVEpisodeCard(episode: $0)
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        Task {
            do { try await work() } catch { actions.showError("Couldn’t reach your server. Try again in a moment.") }
        }
    }
}

/// A season's button: tan text when it's the one shown, a tan fill under focus.
private struct TVSeasonButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        SeasonBody(configuration: configuration, isSelected: isSelected)
    }

    private struct SeasonBody: View {
        @Environment(\.theme) private var theme
        @Environment(\.isFocused) private var isFocused
        let configuration: ButtonStyleConfiguration
        let isSelected: Bool

        var body: some View {
            configuration.label
                .textStyle(.body)
                .foregroundStyle(isFocused ? theme.palette.background : isSelected ? theme.palette.textPrimary : theme.palette.textSecondary)
                .padding(.horizontal, theme.spacing.lg)
                .frame(minHeight: theme.tv.control)
                .background(isFocused ? theme.palette.accent : isSelected ? theme.palette.tint : .clear, in: .rect(cornerRadius: theme.tv.radius))
                .scaleEffect(isFocused ? theme.tv.focusScale : 1)
                .animation(theme.motion.snappy, value: isFocused)
        }
    }
}

/// An episode: its still plays it straight away; its page is a long press away.
private struct TVEpisodeCard: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    @Environment(\.actions) private var actions
    let episode: VideoItem

    var body: some View {
        Button { actions.play(episode, false) } label: {
            TVArtCard(
                title: [episode.episode.map { "\($0)." }, episode.name].compactMap(\.self).joined(separator: " "),
                detail: episode.minutes.map(VideoItem.runtime),
                artwork: store.artwork(episode.still ?? episode.poster, maxPixelWidth: TVPixels.still),
                width: theme.tv.stillWidth,
                ratio: theme.artwork.stillRatio,
                progress: episode.progress,
                isWatched: episode.isPlayed
            )
        }
        .buttonStyle(.tvCard)
        .contextMenu {
            NavigationLink(value: TVRoute.item(episode)) { Label("Go to Episode", glyph: .more) }
            Button(episode.isPlayed ? "Mark as Unwatched" : "Mark as Watched", glyph: episode.isPlayed ? .hideWatched : .watched) {
                Task { try? await store.setPlayed(episode, !episode.isPlayed) }
            }
            if episode.progress != nil {
                Button("Play from the Start", glyph: .skipBack) { actions.play(episode, true) }
            }
        }
    }
}

// MARK: People

struct TVPersonCard: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    let person: Person

    var body: some View {
        NavigationLink(value: TVRoute.person(person)) {
            TVArtCard(
                title: person.name,
                detail: person.role.isEmpty ? nil : person.role,
                artwork: store.artwork(person.art, maxPixelWidth: TVPixels.face),
                width: theme.tv.personWidth,
                ratio: theme.artwork.posterRatio
            )
        }
        .buttonStyle(.tvCard)
    }
}

/// Everything in the library with an actor or director.
struct TVPersonView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    let person: Person
    @State private var items: [VideoItem]?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.tv.cardGap) {
                Text(person.name)
                    .textStyle(.largeTitle)
                    .padding(.horizontal, theme.spacing.screenInset)
                TVPosterGrid(items: store.current(items ?? []))
            }
            .padding(.bottom, theme.tv.shelfGap)
        }
        .overlay {
            if items == nil {
                LoadingMark(size: theme.tv.mark)
            } else if items?.isEmpty == true {
                TVEmptyState("Nothing Here", message: "Nothing with \(person.name) in your library.")
            }
        }
        .task {
            #if DEBUG
            if store.isSample { return items = Array((store.movies ?? []).prefix(5)) }
            #endif
            items = (try? await store.api.withPerson(person.id)) ?? []
        }
    }
}

// MARK: Search

/// Search: titles from the library on the Apple TV as you type, then the server's movies,
/// shows, episodes and people.
struct TVSearchView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    @State private var term = ""
    @State private var results: LibraryClient.SearchResults?
    @State private var failed = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: theme.tv.shelfGap) {
                if trimmed.isEmpty {
                    TVEmptyState("Find a Movie or Show", message: "Search your library by title, or find an actor or director.")
                        .frame(maxWidth: .infinity)
                } else if let results {
                    TVShelf("Movies", items: store.current(results.movies)) { TVCard(item: $0) }
                    TVShelf("Shows", items: store.current(results.shows)) { TVCard(item: $0) }
                    TVShelf("Episodes", items: store.current(results.episodes)) { TVCard(item: $0, shape: .still) }
                    TVShelf("People", items: results.people) { TVPersonCard(person: $0) }
                    if results.isEmpty {
                        TVEmptyState("No Results", message: "Nothing in your library matches “\(trimmed)”.")
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    TVShelf("Movies", items: local(store.movies)) { TVCard(item: $0) }
                    TVShelf("Shows", items: local(store.shows)) { TVCard(item: $0) }
                    if failed {
                        TVEmptyState("Can’t Search Right Now", message: "Your server didn’t answer. Titles on this Apple TV are shown instead.")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.vertical, theme.tv.cardGap)
        }
        .searchable(text: $term, prompt: "Movies, Shows and People")
        .task(id: trimmed) { await search(trimmed) }
    }

    private var trimmed: String { term.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Titles containing every word typed, ignoring case and accents.
    private func local(_ items: [VideoItem]?) -> [VideoItem] {
        let words = trimmed.split(separator: " ").map(String.init)
        return store.current(Array((items ?? []).filter { item in
            words.allSatisfy { item.name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }.prefix(24)))
    }

    private func search(_ query: String) async {
        results = nil
        failed = false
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
            if !Task.isCancelled { failed = true }
        }
    }
}

// MARK: Settings

/// Account, streaming quality and sign-out.
struct TVSettingsView: View {
    @Environment(\.theme) private var theme
    let app: AppModel
    let session: ServerSession
    @AppStorage(PlaybackSettings.qualityKey) private var maxBitrate = PlaybackSettings.original
    @State private var confirmsSignOut = false

    var body: some View {
        Form {
            LetterboxdSettings()
            CaptionPreferences()
            Section("Account") {
                LabeledContent("Signed In As", value: session.userName)
                LabeledContent("Server", value: session.serverName)
            }
            Section {
                Picker("Streaming Quality", selection: $maxBitrate) {
                    ForEach(PlaybackSettings.qualities, id: \.bitrate) { Text($0.title).tag($0.bitrate) }
                }
            } header: {
                Text("Playback")
            } footer: {
                Text("Below Original, the server converts anything bigger. Subtitles and audio tracks are in the player’s menu.")
            }
            Section {
                Button("Sign Out") { confirmsSignOut = true }
            }
            Section("About") {
                LabeledContent("Version", value: Self.version)
            }
        }
        .frame(maxWidth: theme.tv.measure)
        .frame(maxWidth: .infinity)
        .confirmationDialog("Sign out of \(session.serverName)?", isPresented: $confirmsSignOut) {
            Button("Sign Out", role: .destructive) { app.signOut() }
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}
#endif
