import SwiftUI

/// A poster (2:3) with a title and a line of detail under it, for shelves and grids.
public struct PosterTile: View {
    @Environment(\.theme) private var theme
    private let title: String
    private let detail: String?
    private let artwork: ArtworkSource

    /// `detail` is a year or a count, set in mono.
    public init(title: String, detail: String? = nil, artwork: ArtworkSource) {
        self.title = title
        self.detail = detail
        self.artwork = artwork
    }

    public var body: some View {
        TileLayout(title: title, detail: detail) {
            ArtworkView(artwork, ratio: theme.artwork.posterRatio)
        }
    }
}

/// A still (16:9) with how far through it is along the bottom, for Up Next and episodes.
public struct StillTile: View {
    @Environment(\.theme) private var theme
    private let title: String
    private let detail: String?
    private let artwork: ArtworkSource
    private let progress: Double?

    /// `progress` (0 to 1) draws the bar; nil or 0 leaves it out.
    public init(title: String, detail: String? = nil, artwork: ArtworkSource, progress: Double? = nil) {
        self.title = title
        self.detail = detail
        self.artwork = artwork
        self.progress = progress.flatMap { $0.isFinite && $0 > 0 ? min($0, 1) : nil }
    }

    public var body: some View {
        TileLayout(title: title, detail: detail) {
            ArtworkView(artwork, ratio: theme.artwork.stillRatio)
                .overlay(alignment: .bottomLeading) {
                    if let progress {
                        GeometryReader { proxy in
                            theme.palette.background.opacity(0.6)
                                .overlay(alignment: .leading) {
                                    theme.palette.accent.frame(width: proxy.size.width * progress)
                                }
                        }
                        .frame(height: theme.artwork.progressBar)
                    }
                }
        }
        .accessibilityValue(progress.map { "\(Int(($0 * 100).rounded())) percent watched" } ?? "")
    }
}

/// Artwork over its caption: two 20pt lines, two sub-units under the art, as on the music app's tiles.
private struct TileLayout<Art: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    let detail: String?
    @ViewBuilder let art: Art

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            art.padding(.bottom, theme.spacing.sm)
            Text(title)
                .textStyle(.itemTitle)
                .foregroundStyle(theme.palette.textPrimary)
            if let detail {
                Text(detail)
                    .textStyle(.itemMetadata)
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
        // A tile is a fixed number of grid columns: past this size a caption breaks mid-word.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    HStack(alignment: .top, spacing: 12) {
        PosterTile(title: "Movie", detail: "2024", artwork: .placeholder(seed: 1)).frame(width: 110)
        StillTile(title: "Show", detail: "S1 E4", artwork: .placeholder(seed: 2), progress: 0.4).frame(width: 240)
    }
    .padding()
    .background(Theme.dark.palette.background)
}
