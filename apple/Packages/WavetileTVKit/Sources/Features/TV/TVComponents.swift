#if os(tvOS)
import DesignSystem
import SwiftUI
import VideoLibrary

// MARK: Focus styles

/// A button on Apple TV: a faint tan wash at rest, a tan fill with ink text under focus, and a
/// slight press. The LG app's buttons, on tvOS's focus engine.
struct TVTintedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TVTintedBody(configuration: configuration)
    }
}

private struct TVTintedBody: View {
    @Environment(\.theme) private var theme
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let configuration: ButtonStyleConfiguration

    var body: some View {
        configuration.label
            .textStyle(.body)
            .labelStyle(.titleAndIcon)
            .foregroundStyle(isFocused ? theme.palette.background : theme.palette.textPrimary)
            .padding(.horizontal, theme.spacing.lg)
            .frame(minHeight: theme.tv.control)
            .background(isFocused ? theme.palette.accent : theme.palette.tint, in: .rect(cornerRadius: theme.tv.radius))
            .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? theme.tv.pressScale : isFocused ? theme.tv.focusScale : 1)
            .animation(reduceMotion ? nil : theme.motion.snappy, value: isFocused)
            .animation(reduceMotion ? nil : theme.motion.snappy, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == TVTintedButtonStyle {
    static var tvTinted: TVTintedButtonStyle { TVTintedButtonStyle() }
}

/// Artwork that can be focused: a tan frame and a slight lift, the title under it brightening.
struct TVCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TVCardBody(configuration: configuration)
    }
}

private struct TVCardBody: View {
    @Environment(\.theme) private var theme
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let configuration: ButtonStyleConfiguration

    var body: some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? theme.tv.pressScale : isFocused ? theme.tv.focusScale : 1, anchor: .top)
            .environment(\.tvCardFocused, isFocused)
            .animation(reduceMotion ? nil : theme.motion.snappy, value: isFocused)
            .animation(reduceMotion ? nil : theme.motion.snappy, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == TVCardButtonStyle {
    static var tvCard: TVCardButtonStyle { TVCardButtonStyle() }
}

extension EnvironmentValues {
    @Entry var tvCardFocused = false
}

// MARK: Cards

/// Where a card leads: the item's page.
enum TVRoute: Hashable {
    case item(VideoItem)
    case person(Person)
}

/// A poster or still that opens its page, with the long-press menu.
struct TVCard: View {
    enum Shape { case poster, still }
    @Environment(LibraryStore.self) private var store
    @Environment(\.theme) private var theme
    let item: VideoItem
    var shape: Shape = .poster
    @FocusState private var focused: Bool

    var body: some View {
        let item = store.current(item)
        NavigationLink(value: TVRoute.item(item)) {
            TVArtCard(
                title: item.title,
                detail: shape == .still && item.kind == .episode ? [item.episodeCode, item.name].compactMap(\.self).joined(separator: " · ") : store.letterboxd.detail(item),
                artwork: shape == .poster
                    ? store.artwork(item.poster ?? item.still, maxPixelWidth: TVPixels.poster)
                    : store.artwork(item.still ?? item.backdrop ?? item.poster, maxPixelWidth: TVPixels.still),
                width: shape == .poster ? theme.tv.posterWidth : theme.tv.stillWidth,
                ratio: shape == .poster ? theme.artwork.posterRatio : theme.artwork.stillRatio,
                progress: item.progress,
                isWatched: item.isPlayed && item.kind != .collection
            )
        }
        .buttonStyle(.tvCard)
        .focused($focused)
        .onChange(of: focused) { if focused { store.letterboxd.prioritize(item) } }
        .tvItemMenu(item)
    }
}

/// The artwork and its caption, framed in tan when focused.
struct TVArtCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.tvCardFocused) private var isFocused
    let title: String
    let detail: String?
    let artwork: ArtworkSource
    let width: CGFloat
    let ratio: CGFloat
    var progress: Double?
    var isWatched = false

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.sm) {
            ArtworkView(artwork, ratio: ratio, cornerRadius: theme.tv.radius)
                .overlay(alignment: .bottom) {
                    if let progress, progress > 0 {
                        GeometryReader { proxy in
                            theme.palette.accent
                                .frame(width: proxy.size.width * min(progress, 1), height: theme.tv.progressBar)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isWatched {
                        Glyph.check.image
                            .resizable()
                            .frame(width: theme.tv.icon / 2, height: theme.tv.icon / 2)
                            .foregroundStyle(theme.palette.background)
                            .padding(theme.spacing.xs)
                            .background(theme.palette.accent, in: .circle)
                            .padding(theme.spacing.sm)
                            .accessibilityLabel("Watched")
                    }
                }
                .clipShape(.rect(cornerRadius: theme.tv.radius))
                .overlay {
                    RoundedRectangle(cornerRadius: theme.tv.radius)
                        .strokeBorder(theme.palette.accent, lineWidth: theme.tv.focusRing)
                        .opacity(isFocused ? 1 : 0)
                }
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .textStyle(.body)
                    .foregroundStyle(isFocused ? theme.palette.textPrimary : theme.palette.textSecondary)
                if let detail {
                    Text(detail)
                        .textStyle(.monoCaption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
            }
            .lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityValue(progress.map { String(format: "%.0f percent played", $0 * 100) } ?? "")
    }
}

/// Pixel widths for Apple TV's 1080p canvas, at 1× (the 4K picture is upscaled by the TV).
enum TVPixels {
    static let poster = 520, still = 810, hero = 1920, face = 360
}

// MARK: Shelves

/// A titled row of cards that scrolls sideways.
struct TVShelf<Item: Identifiable, Card: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    let items: [Item]
    @ViewBuilder let card: (Item) -> Card

    init(_ title: String, items: [Item], @ViewBuilder card: @escaping (Item) -> Card) {
        self.title = title
        self.items = items
        self.card = card
    }

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: theme.spacing.md) {
                Text(title)
                    .textStyle(.sectionHeader)
                    .padding(.horizontal, theme.spacing.screenInset)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: theme.tv.cardGap) {
                        ForEach(items) { card($0) }
                    }
                    .padding(.horizontal, theme.spacing.screenInset)
                    .padding(.vertical, theme.spacing.lg)
                }
                .scrollClipDisabled()
            }
            .focusSection()
        }
    }
}

/// A grid of posters, six across.
struct TVPosterGrid: View {
    @Environment(\.theme) private var theme
    let items: [VideoItem]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(theme.tv.posterWidth), spacing: theme.tv.cardGap, alignment: .top), count: theme.tv.gridColumns), alignment: .leading, spacing: theme.tv.cardGap) {
            ForEach(items) { TVCard(item: $0) }
        }
        .padding(.horizontal, theme.spacing.screenInset)
        .focusSection()
    }
}

/// The Wavetile message when a screen has nothing, or couldn't load.
struct TVEmptyState: View {
    @Environment(\.theme) private var theme
    let title: String
    let message: String

    init(_ title: String, message: String) {
        self.title = title
        self.message = message
    }

    var body: some View {
        VStack(spacing: theme.spacing.md) {
            Text(title).textStyle(.title)
            Text(message)
                .textStyle(.body)
                .foregroundStyle(theme.palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: theme.tv.fieldWidth)
        .padding(theme.spacing.screenInset)
    }
}

// MARK: Long-press menu

extension View {
    /// Play, Favorite, Watched, Remove from Up Next.
    func tvItemMenu(_ item: VideoItem) -> some View {
        modifier(TVItemMenu(item: item))
    }
}

private struct TVItemMenu: ViewModifier {
    @Environment(LibraryStore.self) private var store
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
            }
            if item.kind != .collection {
                Button(item.isPlayed ? "Mark as Unwatched" : "Mark as Watched", glyph: item.isPlayed ? .hideWatched : .watched) {
                    run { try await store.setPlayed(item, !item.isPlayed) }
                }
            }
            if item.progress != nil {
                Button("Remove from Up Next", glyph: .close) {
                    run { try await store.clearProgress(item) }
                }
            }
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        Task {
            do { try await work() } catch { actions.showError("Couldn’t reach your server. Try again in a moment.") }
        }
    }
}
#endif
