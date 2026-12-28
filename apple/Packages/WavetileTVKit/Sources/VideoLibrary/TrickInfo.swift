import Foundation

/// Scrub thumbnails. The server cuts the film into small pictures laid out in tile sheets; this
/// works out which sheet and which spot on it show a given moment (`src/player/trickplay.ts`).
public struct TrickInfo: Hashable, Sendable, Codable {
    public let width: Int
    public let height: Int
    public let tileWidth: Int
    public let tileHeight: Int
    public let count: Int
    /// Milliseconds between pictures.
    public let interval: Int

    /// Nil unless every number is in range: they come from the server and size the crop.
    public init?(width: Int?, height: Int?, tileWidth: Int?, tileHeight: Int?, count: Int?, interval: Int?) {
        func bounded(_ value: Int?, _ range: ClosedRange<Int>) -> Int? { value.flatMap { range.contains($0) ? $0 : nil } }
        guard let width = bounded(width, 16...4096), let height = bounded(height, 16...4096),
              let tileWidth = bounded(tileWidth, 1...100), let tileHeight = bounded(tileHeight, 1...100),
              let count = bounded(count, 1...1_000_000), let interval = bounded(interval, 100...3_600_000) else { return nil }
        self.width = width
        self.height = height
        self.tileWidth = tileWidth
        self.tileHeight = tileHeight
        self.count = count
        self.interval = interval
    }

    /// Which sheet, and where on it (pixels from the top left), shows `seconds`.
    public struct Thumb: Equatable, Sendable {
        public let sheet: Int
        public let x: Int
        public let y: Int
    }

    public func thumb(at seconds: Double) -> Thumb {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        let raw = (safe * 1000 / Double(interval)).rounded(.down)
        let index = min(count - 1, max(0, raw < Double(count) ? Int(raw) : count - 1))
        let perSheet = tileWidth * tileHeight
        let within = index % perSheet
        return Thumb(sheet: index / perSheet, x: (within % tileWidth) * width, y: (within / tileWidth) * height)
    }

    /// The size closest to `wanted` wide among those the server made for one version.
    public static func pick(_ sizes: [TrickInfo], wanted: Int) -> TrickInfo? {
        sizes.min { abs($0.width - wanted) < abs($1.width - wanted) }
    }
}
