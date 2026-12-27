import CoreGraphics
import DesignSystem
import Testing

/// The grid's column count for each window width. Every iPhone but Duo's inner display must stay at 14.
struct GridTests {
    private let grid = Theme.dark.grid
    private let inset = Theme.dark.spacing.screenInset

    @Test(arguments: [320, 375, 390, 393, 402, 420, 430, 440] as [CGFloat])
    func iPhonesInPortraitHaveFourteenColumns(width: CGFloat) {
        let content = width - 2 * inset
        #expect(grid.columns(in: content) == 14)
        #expect(!grid.isWide(content))
        #expect(grid.coverColumns(grid.halfCover, in: content).count == 2)
    }

    /// Content widths, already without the side bar: closed, open in portrait, open in landscape.
    @Test(arguments: [(342, 14, 2), (629, 21, 3), (827, 28, 4)] as [(CGFloat, CGFloat, Int)])
    func duoGainsColumnsWithWidth(content: CGFloat, columns: CGFloat, covers: Int) {
        #expect(grid.columns(in: content) == columns)
        #expect(grid.coverColumns(grid.halfCover, in: content).count == covers)
        #expect(grid.isWide(content) == (columns > 14))
    }

    @Test(arguments: [342, 400, 629, 827] as [CGFloat])
    func columnsAndGuttersFillTheContentWidth(content: CGFloat) {
        #expect(abs(grid.span(grid.columns(in: content), in: content) - content) < 0.01)
    }

    /// The point of adding columns: a cover keeps about its iPhone size on every display.
    @Test(arguments: [629, 827] as [CGFloat])
    func coversKeepTheirSize(content: CGFloat) {
        let phone = grid.span(grid.halfCover, in: 400)
        #expect(abs(grid.span(grid.halfCover, in: content) - phone) < 12)
    }

    @Test func anUnmeasuredWidthIsSafe() {
        #expect(grid.columns(in: 0) == 14)
        #expect(grid.columnWidth(in: 0) == 0)
    }
}
