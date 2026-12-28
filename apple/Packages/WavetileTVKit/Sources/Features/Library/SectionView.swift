#if os(iOS)
import DesignSystem
import SwiftUI
import VideoLibrary

/// A library section as a poster grid. Movies and Shows sort and filter on the phone, from the
/// whole list (`LibraryArrangement`), and remember how they were left.
struct SectionView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    let section: LibrarySection
    @State private var arrangement: LibraryArrangement
    @State private var favorites: [VideoItem]?

    init(section: LibrarySection) {
        self.section = section
        _arrangement = State(initialValue: Self.saved(section))
    }

    var body: some View {
        let items = shown
        ScrollView {
            LazyVStack(alignment: .leading, spacing: theme.spacing.lg) {
                if arrangement.isFiltered(from: base) {
                    Button("Clear Filters", glyph: .close) { arrangement = arrangement.with(base) }
                        .buttonStyle(.tinted(.small))
                }
                PosterGrid {
                    ForEach(items) { ItemLink(item: $0) }
                }
            }
            .padding(.horizontal, theme.spacing.screenInset)
            .padding(.top, theme.grid.headSpace)
            .padding(.bottom, theme.grid.tailSpace)
        }
        .overlay {
            if source == nil {
                LoadingMark()
            } else if items.isEmpty {
                EmptyState("Nothing Here", message: arrangement.isFiltered(from: base) ? "Nothing matches these filters." : "Nothing in your library yet.")
            }
        }
        .themedBackground()
        .navigationTitle(section.title)
        .listBar(showsTrailing: isArrangeable) { arrangeMenu }
        .onChange(of: arrangement) { UserDefaults.standard.set(try? JSONEncoder().encode(arrangement), forKey: Self.key(section)) }
        .task {
            guard section == .favorites else { return }
            #if DEBUG
            if store.isSample { return favorites = (store.movies ?? []).filter(\.isFavorite) }
            #endif
            favorites = (try? await store.api.favorites()) ?? store.cache.read(.favorites) ?? []
        }
    }

    private var isArrangeable: Bool { section == .movies || section == .shows }

    private var base: LibraryArrangement { section == .movies ? .movies : .shows }

    private var source: [VideoItem]? {
        switch section {
        case .movies: store.movies
        case .shows: store.shows
        case .collections: store.collections
        case .favorites: favorites
        }
    }

    private var shown: [VideoItem] {
        let items = store.current(source ?? [])
        switch section {
        case .movies: return store.letterboxd.arrange(items, using: arrangement)
        case .shows: return arrangement.apply(to: items)
        case .favorites: return items.filter(\.isFavorite)
        case .collections: return items
        }
    }

    private var arrangeMenu: some View {
        Menu {
            Picker("Sort", selection: $arrangement.sort) {
                ForEach(LibraryArrangement.Sort.allCases.filter { section == .movies || ![.letterboxd, .personal, .watchedDate].contains($0) }, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Show", selection: $arrangement.seen) {
                ForEach(LibraryArrangement.Seen.allCases.filter { section == .movies || $0 != .watchlist }, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle("Favorites Only", isOn: $arrangement.favoritesOnly)
            Picker("Decade", selection: $arrangement.decade) {
                Text("Any Decade").tag(Int?.none)
                ForEach(LibraryArrangement.decades(in: source ?? []), id: \.self) { Text("\(String($0))s").tag(Optional($0)) }
            }
            .pickerStyle(.menu)
        } label: {
            TintedBarIcon("Sort and Filter", glyph: .sort)
        }
        .accessibilityLabel("Sort and Filter")
    }

    private static func key(_ section: LibrarySection) -> String { "arrangement.\(section.rawValue)" }

    private static func saved(_ section: LibrarySection) -> LibraryArrangement {
        UserDefaults.standard.data(forKey: key(section)).flatMap { try? JSONDecoder().decode(LibraryArrangement.self, from: $0) }
            ?? (section == .movies ? .movies : .shows)
    }
}

private extension LibraryArrangement {
    /// The sort kept, the filters from `base`.
    func with(_ base: LibraryArrangement) -> LibraryArrangement {
        LibraryArrangement(sort: sort, decade: base.decade, seen: base.seen, favoritesOnly: base.favoritesOnly)
    }
}

/// Everything someone is in.
struct PersonView: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    let person: Person
    @State private var items: [VideoItem]?

    var body: some View {
        ScrollView {
            PosterGrid {
                ForEach(items ?? []) { ItemLink(item: $0) }
            }
            .padding(.horizontal, theme.spacing.screenInset)
            .padding(.top, theme.grid.headSpace)
            .padding(.bottom, theme.grid.tailSpace)
        }
        .overlay {
            if items == nil { LoadingMark() } else if items?.isEmpty == true {
                EmptyState("Nothing Here", message: "Nothing with \(person.name) in your library.")
            }
        }
        .themedBackground()
        .navigationTitle(person.name)
        .listBar()
        .task {
            #if DEBUG
            if store.isSample { return items = Array((store.movies ?? []).prefix(5)) }
            #endif
            items = (try? await store.api.withPerson(person.id)) ?? []
        }
    }
}
#endif
