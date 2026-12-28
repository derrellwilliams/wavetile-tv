#if os(tvOS)
import DesignSystem
import SwiftUI
import VideoLibrary

/// The signed-in app on Apple TV: a sidebar (tvOS's take on the LG app's rail) with Home,
/// Movies, Shows, Kids, Search and Settings, each with its own stack of pages.
struct TVMainView: View {
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    let app: AppModel
    let signedIn: AppModel.SignedIn
    @State private var selection: Tab = DebugFlags.initialTabName.flatMap(Tab.init) ?? .home
    @State private var errorMessage: String?
    @State private var actions = AppActions()

    enum Tab: String, Hashable { case home, movies, shows, kids, search, settings }

    var body: some View {
        TabView(selection: $selection) {
            SwiftUI.Tab(value: Tab.home) {
                stack { TVHomeView(model: signedIn.home) }
            } label: {
                Label("Home", glyph: .home)
            }
            SwiftUI.Tab(value: Tab.movies) {
                stack { TVLibraryView(section: .movies) }
            } label: {
                Label("Movies", glyph: .library)
            }
            SwiftUI.Tab(value: Tab.shows) {
                stack { TVLibraryView(section: .shows) }
            } label: {
                Label("Shows", glyph: .shows)
            }
            SwiftUI.Tab(value: Tab.kids) {
                stack { TVKidsView(home: signedIn.home) }
            } label: {
                Label("Kids", glyph: .kids)
            }
            SwiftUI.Tab(value: Tab.search, role: .search) {
                stack { TVSearchView() }
            }
            SwiftUI.Tab(value: Tab.settings) {
                stack { TVSettingsView(app: app, session: signedIn.session) }
            } label: {
                Label("Settings", glyph: .settings)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .environment(\.actions, actions)
        .environment(signedIn.library)
        .task { await signedIn.library.letterboxd.run() }
        .environment(signedIn.downloads)
        .environment(Connectivity.shared)
        .fullScreenCover(isPresented: Binding(get: { signedIn.player.isOpen }, set: { if !$0 { signedIn.player.close() } })) {
            TVPlayerScreen(model: signedIn.player)
        }
        .alert("Something Went Wrong", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear {
            actions.showError = { errorMessage = $0 }
            actions.play = { [player = signedIn.player] item, fromStart in player.play(item, fromStart: fromStart) }
        }
        .task(id: scenePhase == .active) {
            if scenePhase == .active { await signedIn.library.loadAccount() }
        }
    }

    private func stack(@ViewBuilder _ root: () -> some View) -> some View {
        NavigationStack {
            root().tvRouteDestinations()
        }
    }
}

extension View {
    /// Pages a card can open. Call once, on a tab's root screen, inside its stack.
    func tvRouteDestinations() -> some View {
        navigationDestination(for: TVRoute.self) { route in
            switch route {
            case let .item(item): TVDetailView(item: item)
            case let .person(person): TVPersonView(person: person)
            }
        }
    }
}

// MARK: Home

/// Home: the spotlight (what to carry on with, else the best unwatched films in turn), then
/// Up Next, New to You, Recently Added and Favorites. Kids' things stay on the Kids tab.
struct TVHomeView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    let model: HomeModel
    @State private var spotlightIndex = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: theme.tv.shelfGap) {
                if let item = spotlight {
                    TVHero(item: item, kicker: model.upNext.first == nil ? "New to You" : "Up Next")
                }
                TVShelf("Up Next", items: model.upNext) { TVCard(item: $0, shape: .still) }
                TVShelf("New to You", items: model.newToYou) { TVCard(item: $0) }
                TVShelf("Recently Added", items: model.recentlyAdded) { TVCard(item: $0) }
                TVShelf("Favorites", items: model.favoriteItems) { TVCard(item: $0) }
            }
            .padding(.bottom, theme.tv.shelfGap)
        }
        .ignoresSafeArea(edges: .top)
        .overlay {
            if model.failed || (store.refreshFailed && model.isEmpty) {
                VStack(spacing: theme.spacing.lg) {
                    Text("Can’t Reach Your Server").textStyle(.largeTitle)
                    Text("Check that it’s running and this Apple TV is on the same network.")
                    Button("Try Again") { Task { await model.load() } }.buttonStyle(.tvTinted)
                }
            } else if !model.hasLoaded, model.isEmpty {
                LoadingMark(size: theme.tv.mark)
            } else if model.isEmpty {
                TVEmptyState("Nothing Here Yet", message: "Add movies or shows to your server to see them here.")
            }
        }
        .task { await model.load() }
        .task(id: model.spotlight.count) {
            // The spotlight moves on to the next film every few seconds, as on the TV app.
            guard !reduceMotion, !voiceOver, model.upNext.isEmpty, model.spotlight.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(theme.tv.spotlightSeconds))
                guard !Task.isCancelled else { return }
                let count = model.spotlight.count
                guard count > 1, model.upNext.isEmpty, !reduceMotion, !voiceOver else { return }
                withAnimation(theme.motion.smooth) { spotlightIndex = (spotlightIndex + 1) % count }
            }
        }
    }

    private var spotlight: VideoItem? {
        if let first = model.upNext.first { return first }
        let films = model.spotlight
        return films.isEmpty ? nil : films[spotlightIndex % films.count]
    }
}

/// A big backdrop with the title, facts, overview and Play / More Info, fading into the page.
struct TVHero: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    @Environment(\.actions) private var actions
    let item: VideoItem
    var kicker: String?

    var body: some View {
        let item = store.current(item)
        ZStack(alignment: .bottomLeading) {
            TVBackdrop(item: item)
            VStack(alignment: .leading, spacing: theme.spacing.md) {
                if let kicker {
                    Text(kicker).textStyle(.monoCaption).foregroundStyle(theme.palette.textSecondary)
                }
                Text(item.title).textStyle(.largeTitle).lineLimit(2)
                TVFacts(item: item)
                if let overview = item.overview {
                    Text(overview)
                        .textStyle(.body)
                        .foregroundStyle(theme.palette.textSecondary)
                        .lineLimit(3)
                }
                HStack(spacing: theme.spacing.lg) {
                    if item.isPlayable {
                        Button(item.progress == nil ? "Play" : "Resume", glyph: .play) { actions.play(item, false) }
                            .buttonStyle(.tvTinted)
                    }
                    NavigationLink(value: TVRoute.item(item)) {
                        Label("More Info", glyph: .more)
                    }
                    .buttonStyle(.tvTinted)
                }
                .padding(.top, theme.spacing.sm)
                .focusSection()
            }
            .frame(maxWidth: theme.tv.heroText, alignment: .leading)
            .padding(.horizontal, theme.spacing.screenInset)
            .padding(.bottom, theme.spacing.lg)
        }
        .frame(minHeight: theme.tv.hero)
        .id(item.id)
        .transition(.opacity)
    }
}

/// An item's backdrop, darkening into the page at the bottom and the left so text reads on it.
struct TVBackdrop: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    let item: VideoItem

    var body: some View {
        ArtworkView(store.artwork(item.backdrop ?? item.still ?? item.poster, maxPixelWidth: TVPixels.hero), ratio: theme.artwork.stillRatio)
            .overlay {
                LinearGradient(colors: [theme.palette.background.opacity(0), theme.palette.background], startPoint: .center, endPoint: .bottom)
            }
            .overlay {
                LinearGradient(colors: [theme.palette.background.opacity(0.85), theme.palette.background.opacity(0)], startPoint: .leading, endPoint: .center)
            }
            .frame(maxWidth: .infinity)
    }
}

/// Year, runtime, certificate and rating, in the mono face.
struct TVFacts: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.theme) private var theme
    let item: VideoItem

    var body: some View {
        let facts = store.letterboxd.facts(item)
        if !facts.isEmpty {
            Text(facts.joined(separator: " · "))
                .textStyle(.monoCaption)
                .foregroundStyle(theme.palette.textSecondary)
        }
    }
}

// MARK: Kids

/// Kids' shows and movies and their Up Next, nothing else. A show joins or leaves from its page.
struct TVKidsView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    let home: HomeModel

    var body: some View {
        let upNext = store.onlyKids(HomeShelves.upNext(store.current(home.resumable), store.current(home.nextUp)))
        let shows = store.current(store.shows ?? []).filter(store.kids.isKids)
        let movies = store.current(store.movies ?? []).filter(store.kids.isKids)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: theme.tv.shelfGap) {
                TVShelf("Up Next", items: upNext) { TVCard(item: $0, shape: .still) }
                TVShelf("Shows", items: shows) { TVCard(item: $0) }
                TVShelf("Movies", items: movies) { TVCard(item: $0) }
            }
            .padding(.bottom, theme.tv.shelfGap)
        }
        .overlay {
            if store.shows == nil {
                LoadingMark(size: theme.tv.mark)
            } else if shows.isEmpty, movies.isEmpty {
                TVEmptyState("No Kids’ Shows Yet", message: "Shows rated TV-Y or TV-Y7, or listed as Children or Kids on your server, show up here. To add one, open it and choose Add to Kids.")
            }
        }
        .task { await home.load() }
    }
}
#endif
