import SwiftUI

/// A vertical grid of half covers (movies, shows, collections): 2-up on an iPhone in
/// portrait, 3- or 4-up on iPhone Duo's inner display, so covers keep their size and more of them
/// show. Goes in a container already inset to the screen margins.
public struct CoverGrid<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.gridContentWidth) private var contentWidth
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        LazyVGrid(
            columns: theme.grid.coverColumns(theme.grid.halfCover, in: contentWidth),
            alignment: .leading,
            spacing: theme.grid.gutter
        ) {
            content
        }
    }
}
