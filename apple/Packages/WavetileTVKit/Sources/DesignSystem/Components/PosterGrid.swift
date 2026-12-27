import SwiftUI

/// A vertical grid of posters: 3-up on an iPhone in portrait (a poster's 4 of 14 columns), more
/// in a wider window. Goes in a container already inset to the screen margins.
public struct PosterGrid<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.gridContentWidth) private var contentWidth
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        LazyVGrid(
            columns: theme.grid.coverColumns(theme.grid.posterCover, in: contentWidth),
            alignment: .leading,
            // Rows a module apart under their captions.
            spacing: theme.grid.lines(1)
        ) {
            content
        }
    }
}
