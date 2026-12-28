import Foundation

/// One subtitle line on screen, as plain text (`src/subtitles/cues.ts`, without the styling).
/// Cue text is untrusted: it's only ever drawn as text, and every size is capped.
public struct Cue: Hashable, Sendable, Codable {
    public let start: Double
    public let end: Double
    public let text: String

    public init(start: Double, end: Double, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

public enum Cues {
    static let maxCues = 20_000
    static let maxLines = 6
    static let maxLine = 300
    static let maxText = 1000
    static let maxSeconds = 360_000.0
    public static let maxFile = 5_000_000

    /// WebVTT (and SRT, whose timing line is the same) to cues sorted by start.
    public static func parseVTT(_ file: String) -> [Cue] {
        guard file.utf8.count <= maxFile else { return [] }
        var entries: [Cue] = []
        let normalized = file.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for block in normalized.split(separator: /\n{2,}/) {
            let rows = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let at = rows.firstIndex(where: { $0.contains("-->") }), at <= 1 else { continue }
            let parts = rows[at].components(separatedBy: "-->")
            guard parts.count == 2, let start = time(parts[0]),
                  let end = time(parts[1].trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? "") else { continue }
            entries.append(Cue(start: start, end: end, text: rows[(at + 1)...].joined(separator: "\n")))
            if entries.count >= maxCues { break }
        }
        return build(entries)
    }

    /// "00:01:02.500", "01:02.500", "1:02,5" to seconds, or nil.
    public static func time(_ text: String) -> Double? {
        guard let found = text.trimmingCharacters(in: .whitespaces).wholeMatch(of: /(?:(\d{1,3}):)?(\d{1,2}):(\d{2})[.,](\d{1,3})/) else { return nil }
        let hours = found.1.flatMap { Double($0) } ?? 0
        guard let minutes = Double(found.2), let seconds = Double(found.3), let fraction = Double("0.\(found.4)") else { return nil }
        let total = hours * 3600 + minutes * 60 + seconds + fraction
        return total <= maxSeconds ? total : nil
    }

    /// Cue text to plain lines: tags (WebVTT, SRT's HTML-ish ones, ASS override blocks) dropped,
    /// entities decoded, lines trimmed and capped.
    public static func plain(_ raw: String) -> String {
        var text = String(raw.prefix(maxText * 3))
        text = text.replacing(/\{[^}]*\}/, with: "")
        text = text.replacing(/\\[Nn]/, with: "\n")
        text = text.replacing(/<br\s*\/?>/.ignoresCase(), with: "\n")
        text = text.replacing(/<\/?[a-zA-Z][a-zA-Z0-9]*(?:[.\s][^<>]*)?\/?>|<\d{1,2}:\d{2}(?::\d{2})?[.,]\d{1,3}>/, with: "")
        text = decode(text)
        var kept: [String] = []
        var total = 0
        for line in text.split(separator: "\n") {
            let trimmed = String(line.trimmingCharacters(in: .whitespaces).prefix(maxLine))
            guard !trimmed.isEmpty else { continue }
            total += trimmed.count
            if total > maxText || kept.count >= maxLines { break }
            kept.append(trimmed)
        }
        return kept.joined(separator: "\n")
    }

    private static let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "lrm": "", "rlm": ""]

    private static func decode(_ text: String) -> String {
        text.replacing(/&(#[xX][0-9a-fA-F]{1,6}|#\d{1,7}|[a-zA-Z]{2,6});/) { match in
            let name = String(match.1)
            if name.hasPrefix("#") {
                let isHex = name.dropFirst().first.map { $0 == "x" || $0 == "X" } ?? false
                let code = isHex ? UInt32(name.dropFirst(2), radix: 16) : UInt32(name.dropFirst())
                guard let code, code >= 32, let scalar = Unicode.Scalar(code) else { return "" }
                return String(Character(scalar))
            }
            return named[name.lowercased()] ?? String(match.0)
        }
    }

    static func build(_ entries: [Cue]) -> [Cue] {
        entries.compactMap { entry -> Cue? in
            guard entry.end > entry.start else { return nil }
            let text = plain(entry.text)
            return text.isEmpty ? nil : Cue(start: entry.start, end: entry.end, text: text)
        }
        .sorted { $0.start < $1.start }
    }

    /// The text showing at `seconds` (overlapping cues joined, at most three), or nil.
    /// `cues` must be sorted by start.
    public static func text(_ cues: [Cue], at seconds: Double) -> String? {
        var low = 0, high = cues.count - 1, last = -1
        while low <= high {
            let mid = (low + high) / 2
            if cues[mid].start <= seconds { last = mid; low = mid + 1 } else { high = mid - 1 }
        }
        var found: [String] = []
        var index = last
        // Cues can overlap, so a few earlier ones may still be showing.
        while index >= 0, index > last - 8, found.count < 3 {
            if cues[index].end > seconds { found.insert(cues[index].text, at: 0) }
            index -= 1
        }
        return found.isEmpty ? nil : found.joined(separator: "\n")
    }
}
