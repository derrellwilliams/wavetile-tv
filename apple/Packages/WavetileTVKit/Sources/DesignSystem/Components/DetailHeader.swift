#if os(iOS)
import SwiftUI

/// The title block under a detail page's hero art (album, playlist, show, episode), so every
/// page uses the same type: 36 title, 18 subtitle, 17 mono metadata.
/// Compact titles (episodes) are 22: they run long.
public struct DetailHeader<Subtitle: View>: View {
    @Environment(\.theme) private var theme
    private let title: String
    private let metadata: String?
    private let compact: Bool
    private let subtitle: Subtitle

    /// `compact` uses the 22pt title, for titles that run long (podcast episodes).
    public init(_ title: String, metadata: String? = nil, compact: Bool = false, @ViewBuilder subtitle: () -> Subtitle) {
        self.title = title
        self.metadata = metadata
        self.compact = compact
        self.subtitle = subtitle()
    }

    public var body: some View {
        // Flush left on the screen margin, like the rest of the grid.
        VStack(alignment: .leading, spacing: theme.spacing.xs) {
            Text(title)
                .textStyle(compact ? .title : .largeTitle)
                // Only 36pt titles are tightened.
                .tracking(compact ? 0 : theme.typography.displayTracking)
                .foregroundStyle(theme.palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            subtitle
            if let metadata, !metadata.isEmpty {
                Text(metadata)
                    // Body size, like the artist bio, so year and length read at a glance.
                    .textStyle(.monoBody)
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, theme.spacing.screenInset)
        // The same break before the buttons as between the artist page's buttons and bio.
        .padding(.bottom, theme.spacing.sm)
    }
}

extension DetailHeader where Subtitle == EmptyView {
    public init(_ title: String, metadata: String? = nil) {
        self.init(title, metadata: metadata) { EmptyView() }
    }
}

/// A detail page's secondary name (artist, publisher, show), one step under the title. Wrap it in a link to make it tappable.
public struct DetailSubtitle: View {
    @Environment(\.theme) private var theme
    private let text: String
    private let compact: Bool

    /// `compact` uses 18pt for show names beneath episode titles.
    public init(_ text: String, compact: Bool = false) {
        self.text = text
        self.compact = compact
    }

    public var body: some View {
        Text(text)
            .textStyle(compact ? .sectionHeader : .lead)
            .foregroundStyle(theme.palette.textPrimary)
    }
}

/// The top of an album, artist, playlist or collection page: `ArtworkHero` edge to edge with the
/// title block and buttons under it. In a wide window (iPhone Duo's inner display), where that art
/// would fill the screen, it's a spotlight cover on the margin with the block beside it. On the
/// leading page of a `DetailSpread` (Duo open in landscape, 14 columns like an iPhone) it's the
/// hero again, edge to edge in that half, as Apple Music does there.
public struct DetailHero<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.gridContentWidth) private var contentWidth
    @Environment(\.spreadLeadInset) private var spreadLeadInset
    private let artwork: ArtworkSource
    private let fadesIntoPage: Bool
    private let content: Content

    /// `content` insets itself to the screen margins, as `DetailHeader` does.
    public init(artwork: ArtworkSource, fadesIntoPage: Bool = true, @ViewBuilder content: () -> Content) {
        self.artwork = artwork
        self.fadesIntoPage = fadesIntoPage
        self.content = content()
    }

    public var body: some View {
        let isWide = theme.grid.isWide(contentWidth)
        let layout = isWide
            ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 0))
            : AnyLayout(VStackLayout(spacing: theme.spacing.md))
        layout {
            // One branch per shape for the art only: the block keeps its identity when the phone folds.
            if isWide {
                ArtworkView(artwork, cornerRadius: theme.radius.artwork)
                    .gridSpan(theme.grid.spotlightCover, square: true)
                    .padding(.leading, theme.spacing.screenInset)
            } else {
                ArtworkHero(artwork: artwork, fadesIntoPage: fadesIntoPage)
            }
            VStack(spacing: theme.spacing.md) { content }
                .padding(.leading, spreadLeadInset)
        }
        .padding(.top, isWide ? theme.grid.headSpace : 0)
    }
}

extension View {
    /// Chrome for a scrolling detail page that starts with artwork: the art runs under the
    /// navigation bar with no bar background or edge blur. A page that starts with `DetailHero`
    /// passes `bleedsWhenWide: false`: in a wide window its art starts below the bar.
    public func detailPageChrome(bleedsWhenWide: Bool = true) -> some View {
        modifier(DetailPageChrome(bleedsWhenWide: bleedsWhenWide))
    }
}

private struct DetailPageChrome: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.gridContentWidth) private var contentWidth
    let bleedsWhenWide: Bool

    func body(content: Content) -> some View {
        // A spread's leading page bleeds on its own (`DetailSpread`); its other page stays clear.
        let bleeds = !theme.grid.isSpread(contentWidth) && (bleedsWhenWide || !theme.grid.isWide(contentWidth))
        content
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: bleeds ? .top : [])
            .scrollEdgeEffectHidden(true, for: .top)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .themedBackground()
            .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
