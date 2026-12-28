#if os(iOS)
import SwiftUI

/// A scrolling detail page (album, playlist, collection, artist, episode) in two parts: its lead
/// (art, title, main buttons) and the rest (tracks, albums, notes). On iPhone Duo's inner display
/// in landscape (`Grid.isSpread`) they're two iPhone-wide pages either side of the fold, each
/// scrolling on its own, so nothing sits on the crease and the art stays in view. Anywhere else
/// it's one column, lead first, as on every iPhone.
public struct DetailSpread<Lead: View, Rest: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.gridContentWidth) private var contentWidth
    @Environment(\.layoutDirection) private var layoutDirection
    private let alignment: HorizontalAlignment
    private let spacing: CGFloat?
    private let leadBleeds: Bool
    private let lead: Lead
    private let rest: Rest

    /// `alignment` and `spacing` are the column's (nil spacing is one module), and each page's
    /// in a spread. `leadBleeds` (a lead that starts with `DetailHero`) runs the leading page's art
    /// to the screen's left edge, as Apple Music's does.
    public init(
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        leadBleeds: Bool = true,
        @ViewBuilder lead: () -> Lead,
        @ViewBuilder rest: () -> Rest
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.leadBleeds = leadBleeds
        self.lead = lead()
        self.rest = rest()
    }

    public var body: some View {
        let spacing = spacing ?? theme.grid.lines(1)
        if #available(iOS 27.1, tvOS 27.1, *), theme.grid.isSpread(contentWidth) {
            ArrangementView {
                ScrollView {
                    VStack(alignment: alignment, spacing: spacing) { lead }
                        .padding(.bottom, theme.grid.tailSpace)
                }
                .scrollBounceBehavior(.basedOnSize)
                .modifier(SpreadPage(estimate: pageEstimate, bleed: bleedsLeading ? [.top, .leading] : .top))
            } secondary: {
                ScrollView {
                    VStack(alignment: alignment, spacing: spacing) { rest }
                        .padding(.top, theme.grid.headSpace)
                        .padding(.bottom, theme.grid.tailSpace)
                }
                .modifier(SpreadPage(estimate: pageEstimate))
            }
            // Side by side only: 28 columns is always landscape, but never let a closed phone
            // drop the second page.
            .arrangementViewStyle(.split.axes(.horizontal))
        } else {
            ScrollView {
                VStack(alignment: alignment, spacing: spacing) {
                    lead
                    rest
                }
                .padding(.bottom, theme.grid.tailSpace)
            }
        }
    }

    /// Only left to right: the side bar is on the other edge.
    private var bleedsLeading: Bool {
        leadBleeds && layoutDirection == .leftToRight
    }

    /// A page's content width before it's measured: half the window, less its own insets.
    private var pageEstimate: CGFloat {
        contentWidth / 2 - theme.spacing.screenInset
    }
}

/// One page of a spread: its own grid, 14 columns, so covers, shelves and rows lay out as on an
/// iPhone. The leading page runs under the top of the screen, as the page does on an iPhone (the
/// other page stays below it; `detailPageChrome` leaves a spread alone), and with `.leading` to
/// the screen's left edge. Measured outside that, so the grid is the visible width.
private struct SpreadPage: ViewModifier {
    @Environment(\.theme) private var theme
    let estimate: CGFloat
    var bleed: Edge.Set = []
    @State private var width: CGFloat?
    /// The left inset the page runs under: passed down so the text stays clear of it.
    @State private var leadingInset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .scrollIndicators(.hidden)
            .environment(\.gridContentWidth, width.map { $0 - 2 * theme.spacing.screenInset } ?? estimate)
            .environment(\.spreadLeadInset, bleed.contains(.leading) ? leadingInset : 0)
            .ignoresSafeArea(.container, edges: bleed)
            .onGeometryChange(for: CGSize.self) {
                CGSize(width: $0.size.width, height: $0.safeAreaInsets.leading)
            } action: {
                width = $0.width
                leadingInset = $0.height
            }
    }
}

extension EnvironmentValues {
    /// How far a spread's leading page runs past the safe area on the left (`DetailSpread`), so
    /// `DetailHero`'s text keeps to the margin while its art reaches the edge.
    @Entry var spreadLeadInset: CGFloat = 0
}
#endif
