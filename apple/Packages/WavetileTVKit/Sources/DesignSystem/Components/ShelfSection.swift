import SwiftUI

/// A titled, horizontally scrolling shelf (Home's "Up Next", "Recently Added Movies").
/// Posters or stills (`span` grid columns wide) a gutter apart; snaps to tiles and keeps the
/// screen margins.
public struct ShelfSection<Item: Identifiable, Tile: View, Header: View>: View {
    @Environment(\.theme) private var theme
    private let items: [Item]
    private let span: KeyPath<Theme.Grid, CGFloat>
    private let header: Header
    private let tile: (Item) -> Tile

    /// A shelf under a custom header (inset to the screen margins by the shelf).
    public init(items: [Item], span: KeyPath<Theme.Grid, CGFloat> = \.posterCover, @ViewBuilder header: () -> Header, @ViewBuilder tile: @escaping (Item) -> Tile) {
        self.items = items
        self.span = span
        self.header = header()
        self.tile = tile
    }

    public var body: some View {
        // The title's 24pt line and this gap make two modules, so the tiles start on the grid.
        VStack(alignment: .leading, spacing: theme.spacing.lg) {
            header
                .padding(.horizontal, theme.spacing.screenInset)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: theme.grid.gutter) {
                    ForEach(items) { item in
                        tile(item)
                            .gridSpan(theme.grid[keyPath: span])
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, theme.spacing.screenInset, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
    }
}

public extension ShelfSection where Header == ShelfTitle {
    /// A shelf under a plain title.
    init(_ title: String, items: [Item], span: KeyPath<Theme.Grid, CGFloat> = \.posterCover, @ViewBuilder tile: @escaping (Item) -> Tile) {
        self.init(items: items, span: span, header: { ShelfTitle(title) }, tile: tile)
    }
}

/// A shelf's section header.
public struct ShelfTitle: View {
    @Environment(\.theme) private var theme
    private let title: String

    public init(_ title: String) {
        self.title = title
    }

    public var body: some View {
        Text(title)
            .textStyle(.sectionHeader)
            .foregroundStyle(theme.palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

#Preview {
    struct Sample: Identifiable { let id: Int }
    return ShelfSection("Recently Added", items: (0..<8).map(Sample.init)) { item in
        PosterTile(title: "Movie \(item.id)", detail: "2024", artwork: .placeholder(seed: item.id))
    }
}
