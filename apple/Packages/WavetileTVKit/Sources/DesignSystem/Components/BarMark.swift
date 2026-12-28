#if os(iOS)
import SwiftUI

/// The cube centered in Home's bar. It turns with a pull to refresh, turns briskly while the
/// refresh runs, then carries on round to its resting pose. (The music app has these the other way
/// round: its wave in the bar, its cube in the pull.) Reduce Motion holds the resting pose.
public struct BarMark: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let pulse: RefreshPulse?

    @State private var refresh: (start: Date, turn: Double)?
    @State private var settle: (start: Date, from: Double)?
    /// The refresh is over but the content is still on its way up: the pull no longer turns the cube.
    @State private var ignoresPull = false

    /// Quarter turns by the time a pull starts a refresh.
    private static let turnsPerPull = 3.0
    /// Faster than the loading mark, so a refresh reads as busy.
    private static let move = 0.4, hold = 0.12
    private static let settleTime = 0.7

    public init(pulse: RefreshPulse?) {
        self.pulse = pulse
    }

    private var isRefreshing: Bool { pulse?.isRefreshing ?? false }
    private var progress: Double { Double(pulse?.progress ?? 0) }

    public var body: some View {
        TimelineView(.animation(paused: reduceMotion || (refresh == nil && settle == nil))) { context in
            let turn = turn(at: context.date)
            Canvas { canvas, size in
                WavetileMark.draw(in: &canvas, size: size, turn: turn, color: theme.palette.accent)
            }
        }
        .frame(width: theme.artwork.barMark, height: theme.artwork.barMark)
        .accessibilityHidden(true)
        .onChange(of: isRefreshing) { _, refreshing in
            let now = Date.now
            if refreshing {
                refresh = (now, turn(at: now))
                settle = nil
                ignoresPull = false
            } else {
                settle = (now, turn(at: now))
                refresh = nil
                ignoresPull = progress > 0
            }
        }
        .onChange(of: progress == 0) { _, atRest in
            if atRest { ignoresPull = false }
        }
        .task(id: settle?.start) {
            guard settle != nil, (try? await Task.sleep(for: .seconds(Self.settleTime))) != nil else { return }
            settle = nil
        }
    }

    private func turn(at date: Date) -> Double {
        if reduceMotion { return 0 }
        if let refresh {
            return refresh.turn + WavetileMark.turn(at: date.timeIntervalSince(refresh.start), move: Self.move, hold: Self.hold)
        }
        if let settle {
            let x = min(1, max(0, date.timeIntervalSince(settle.start) / Self.settleTime))
            return settle.from + (Self.restingTurn(after: settle.from) - settle.from) * (1 - pow(1 - x, 3))
        }
        return ignoresPull ? 0 : progress * Self.turnsPerPull
    }

    /// The next turn that looks like the resting pose. A quarter turn moves every edge to a new
    /// side, so only each fourth one does.
    static func restingTurn(after turn: Double) -> Double {
        (turn / 4).rounded(.up) * 4
    }
}

#Preview {
    BarMark(pulse: nil)
        .padding()
        .background(Theme.dark.palette.background)
}
#endif
