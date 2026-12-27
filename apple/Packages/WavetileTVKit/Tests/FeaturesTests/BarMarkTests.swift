import Testing
@testable import DesignSystem

/// After a refresh the cube goes on round to a pose that looks like the one it rests in.
@MainActor struct BarMarkTests {
    @Test(arguments: [(0.0, 0.0), (0.2, 4), (3, 4), (4, 4), (4.1, 8), (11.9, 12)])
    func itLandsOnAWholeRevolution(turn: Double, rest: Double) {
        #expect(BarMark.restingTurn(after: turn) == rest)
    }
}
