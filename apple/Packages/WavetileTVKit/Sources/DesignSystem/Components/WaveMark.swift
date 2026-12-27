import SwiftUI

/// The Wavetile mark: one hand-drawn line of six lobes (wave.svg, 92 × 15).
///
/// Static by default. Animating, a soft ripple travels left to right through the lobes, swelling
/// and settling each in turn like a signal passing through; it starts from the resting line, so
/// it picks up from the launch image without a jump. Reduce Motion holds the resting line.
public struct WaveMark: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let isAnimating: Bool
    private let width: CGFloat
    private let strength: Double
    private let lineWidth: CGFloat?
    private let color: Color?
    private let period: Double
    private let scrub: Double

    /// `strength` is how far the ripple swells each lobe (0.32 = 32%); `period` is the seconds it
    /// takes to cross the line; `lineWidth` defaults to the drawn stroke at `width`; `color`
    /// defaults to the accent. `scrub` moves a ripple by hand, alongside any animation: 0 is the
    /// resting line, and from there the ripple swells in and travels as it grows (a pull to
    /// refresh's progress, where 1 starts the refresh).
    public init(isAnimating: Bool = false, width: CGFloat = 92, strength: Double = 0.32, period: Double = WaveMark.period, scrub: Double = 0, lineWidth: CGFloat? = nil, color: Color? = nil) {
        self.isAnimating = isAnimating
        self.width = width
        self.strength = strength
        self.period = period
        self.scrub = scrub
        self.lineWidth = lineWidth
        self.color = color
    }

    private var active: Bool { isAnimating && !reduceMotion }
    /// When this mark started rippling, and when it stopped (cleared once it has settled).
    @State private var startedAt: Date?
    @State private var stoppedAt: Date?

    public var body: some View {
        TimelineView(.animation(paused: !active && stoppedAt == nil)) { context in
            let date = context.date
            // Eases in from the resting line when it starts and back to it when it stops, from
            // wherever the ripple is; the phase follows the shared epoch so marks stay in step.
            let level = active
                ? Self.rampIn(date.timeIntervalSince(startedAt ?? date))
                : stoppedAt.map { 1 - Self.rampIn(date.timeIntervalSince($0)) } ?? 0
            // A shape, not a Canvas: in track rows a Canvas kept its first frame while the
            // timeline ticked, so the playing marker sat still.
            let animated = Self.swell(at: date.timeIntervalSince(Self.epoch), period: period, strength: strength * level)
            WaveShape(swell: Self.adding(animated, scrubbed))
                .stroke(color ?? theme.palette.accent, style: StrokeStyle(lineWidth: lineWidth ?? Self.lineWidth(forWidth: width), lineCap: .round))
        }
        // Room above and below for the ripple's tallest swell.
        .frame(width: width, height: Self.height(forWidth: width) * (1 + strength))
        .accessibilityHidden(true)
        .onAppear { if active { startedAt = .now } }
        .onChange(of: active) { _, isActive in
            if isActive {
                startedAt = .now
                stoppedAt = nil
            } else {
                stoppedAt = .now
            }
        }
        .task(id: stoppedAt) {
            guard stoppedAt != nil, (try? await Task.sleep(for: .seconds(0.4))) != nil else { return }
            stoppedAt = nil
        }
    }

    /// The hand-moved ripple, or nil at rest. Reduce Motion holds the resting line, as the pull
    /// to refresh's mark does.
    private var scrubbed: [CGFloat]? {
        guard scrub > 0, !reduceMotion else { return nil }
        return Self.swell(at: scrub * Self.scrubTravel, period: 1, strength: Self.scrubStrength * min(1, scrub))
    }

    /// Two ripples on one line: each lobe's swell beyond the drawn shape adds up.
    static func adding(_ swell: [CGFloat], _ other: [CGFloat]?) -> [CGFloat] {
        guard let other else { return swell }
        return zip(swell, other).map { $0 + $1 - 1 }
    }

    /// How many times a scrubbed ripple crosses the line by a scrub of 1.
    static let scrubTravel = 0.5
    /// How far a full scrub swells each lobe: a little less than the animated ripple, so the
    /// pull reads without the line thrashing.
    static let scrubStrength = 0.25

    /// Shared phase origin, so every mark on screen ripples in step.
    static let epoch = Date()

    /// Seconds for the ripple to cross the line once.
    public static let period = 1.6

    public static func height(forWidth width: CGFloat) -> CGFloat {
        WaveShape.viewBox.height * width / WaveShape.viewBox.width
    }

    public static func lineWidth(forWidth width: CGFloat) -> CGFloat {
        WaveShape.lineWidth * width / WaveShape.viewBox.width
    }

    /// Eases the ripple in from (or, inverted, out to) the resting line over 0.4 s.
    static func rampIn(_ elapsed: TimeInterval) -> Double {
        let x = min(1, max(0, elapsed / 0.4))
        return x * x * (3 - 2 * x)
    }

    /// Per-lobe height multipliers (1 is the drawn shape): a sine pulse moving along the lobes.
    public static func swell(at elapsed: TimeInterval, period: Double = period, strength: Double) -> [CGFloat] {
        (0..<WaveShape.lobes.count).map { index in
            let phase = 2 * .pi * (elapsed / period) - Double(index) * 0.75
            return 1 + CGFloat(strength * sin(phase))
        }
    }

    /// The wave's path, `width` wide, with its baseline centered on `center`.
    public static func path(width: CGFloat, center: CGPoint, swell: [CGFloat] = []) -> Path {
        let height = height(forWidth: width)
        let origin = CGPoint(x: center.x - width / 2, y: center.y - height / 2)
        return WaveShape(swell: swell).path(in: CGRect(origin: origin, size: CGSize(width: width, height: height)))
    }

    /// Strokes the wave into a canvas.
    public static func draw(in canvas: inout GraphicsContext, width: CGFloat, center: CGPoint, swell: [CGFloat], color: Color, lineWidth: CGFloat? = nil) {
        canvas.stroke(
            path(width: width, center: center, swell: swell),
            with: .color(color),
            style: StrokeStyle(lineWidth: lineWidth ?? Self.lineWidth(forWidth: width), lineCap: .round)
        )
    }
}

/// wave.svg as a shape. Each lobe is one cubic from baseline to baseline; `swell` scales how far
/// its control points reach from the baseline. The baseline sits at the rect's vertical middle.
nonisolated struct WaveShape: Shape {
    var swell: [CGFloat] = []

    static let viewBox = CGSize(width: 92, height: 15)
    static let lineWidth: CGFloat = 2
    static let baseline: CGFloat = 7.9

    /// End x, the two control x's, and the control y, straight from the SVG path.
    static let lobes: [(end: CGFloat, c1: CGFloat, c2: CGFloat, y: CGFloat)] = [
        (16, 6, 11, -1.3),
        (31, 20.5109, 25.5109, 15.3),
        (46, 36, 41, 0.5),
        (61, 51.2703, 56.2703, 16.1),
        (76, 66, 71, -0.3),
        (91, 80.6341, 85.6341, 14.9),
    ]

    func path(in rect: CGRect) -> Path {
        let scale = rect.width / Self.viewBox.width
        let midY = rect.midY
        let point = { (x: CGFloat, y: CGFloat) in
            CGPoint(x: rect.minX + x * scale, y: midY + (y - Self.baseline) * scale)
        }
        var path = Path()
        path.move(to: point(1, Self.baseline))
        for (index, lobe) in Self.lobes.enumerated() {
            let reach = (lobe.y - Self.baseline) * (swell.indices.contains(index) ? swell[index] : 1)
            path.addCurve(
                to: point(lobe.end, Self.baseline),
                control1: point(lobe.c1, Self.baseline + reach),
                control2: point(lobe.c2, Self.baseline + reach)
            )
        }
        return path
    }
}

#Preview {
    VStack(spacing: 48) {
        WaveMark(isAnimating: true, width: 180)
        WaveMark(width: 104)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Theme.dark.palette.background)
}
