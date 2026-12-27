import SwiftUI

/// Edge-to-edge square artwork at the top of a detail page. Its bottom edge fades into the
/// page background so the art doesn't end on a hard line.
public struct ArtworkHero: View {
    @Environment(\.theme) private var theme
    private let artwork: ArtworkSource
    private let fadesIntoPage: Bool

    /// `fadesIntoPage: false` shows the art whole, ending on its own edge. Playlists and
    /// collections without a picture of their own use it: their generated covers carry a
    /// caption along the bottom.
    public init(artwork: ArtworkSource, fadesIntoPage: Bool = true) {
        self.artwork = artwork
        self.fadesIntoPage = fadesIntoPage
    }

    public var body: some View {
        ArtworkView(artwork, cornerRadius: 0)
            .overlay { fadeOverlay }
            .overlay(alignment: .bottom) {
                if fadesIntoPage { SeamCover() }
            }
    }

    // Over the bottom 45%, eased (smoothstep) rather than linear: a linear fade shows a
    // line where it starts, most on light art.
    @ViewBuilder private var fadeOverlay: some View {
        if fadesIntoPage {
            LinearGradient(stops: Self.fade.map { .init(color: theme.palette.background.opacity($0.opacity), location: $0.location) },
                           startPoint: .top, endPoint: .bottom)
        }
    }

    private static let fade: [(location: CGFloat, opacity: Double)] = (0...10).map { step in
        let t = Double(step) / 10
        return (0.55 + 0.45 * t, t * t * (3 - 2 * t))
    }
}

/// A strip of the page background straddling the bottom edge of a view that fades into the
/// page (`ArtworkHero`, `ArtworkSpotlight`'s backdrop). While a zoom transition scales the page,
/// that edge lands between pixels and its antialiased last row lets a light line of the art
/// through the fade; the strip hides it, and below the edge it is background on background.
/// Overlay it with `alignment: .bottom`.
struct SeamCover: View {
    @Environment(\.theme) private var theme
    /// How far the strip reaches above and below the edge.
    private let reach: CGFloat = 2

    var body: some View {
        theme.palette.background
            .frame(height: reach * 2)
            .offset(y: reach)
    }
}
