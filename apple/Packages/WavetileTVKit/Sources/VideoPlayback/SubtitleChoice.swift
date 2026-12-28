import Foundation
import VideoLibrary

/// The subtitle choice made on a page, kept for the next time that film or show plays
/// (`src/subtitles/choice.ts`). A film or episode names a track; a show names a language, since
/// each episode numbers its tracks differently.
public enum SubtitleChoice: Hashable, Sendable, Codable {
    case off
    case track(Int)
    case language(String)

    /// The track to start with: a stream number, `.some(nil)` for Off, or nil to leave it to the
    /// server's default (no choice, or the chosen track isn't on this film).
    public func resolve(in tracks: [SubtitleTrack]) -> Int?? {
        switch self {
        case .off:
            return .some(nil)
        case let .track(index):
            return tracks.contains { $0.index == index } ? .some(index) : nil
        case let .language(code):
            let same = tracks.filter { $0.language?.lowercased() == code }
            // Full dialogue before forced signs, plain before hearing-impaired.
            let best = same.first { !$0.isForced && !$0.isSDH } ?? same.first { !$0.isForced } ?? same.first
            return best.map { .some($0.index) } ?? nil
        }
    }

    /// The menu's name for it.
    public func describe(in tracks: [SubtitleTrack]) -> String {
        switch self {
        case .off: "Off"
        case let .language(code): languageName(code)
        case let .track(index): tracks.first { $0.index == index }?.label.components(separatedBy: " · ").first ?? "Default"
        }
    }

    /// Checked when read back.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = try c.decode(String.self)
        if raw == "off" {
            self = .off
        } else if raw.hasPrefix("t:"), let index = Int(raw.dropFirst(2)), (0...1000).contains(index) {
            self = .track(index)
        } else if raw.hasPrefix("l:"), raw.dropFirst(2).wholeMatch(of: /[A-Za-z]{2,12}/) != nil {
            self = .language(raw.dropFirst(2).lowercased())
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "bad choice")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .off: try c.encode("off")
        case let .track(index): try c.encode("t:\(index)")
        case let .language(code): try c.encode("l:\(code)")
        }
    }
}

/// Saved choices, by film, episode or show ID.
public struct SubtitleChoices {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func choice(for id: String) -> SubtitleChoice? {
        guard Self.isID(id), let data = defaults.data(forKey: "subtitle.\(id)") else { return nil }
        return try? JSONDecoder().decode(SubtitleChoice.self, from: data)
    }

    public func save(_ choice: SubtitleChoice?, for id: String) {
        guard Self.isID(id) else { return }
        defaults.set(choice.flatMap { try? JSONEncoder().encode($0) }, forKey: "subtitle.\(id)")
    }

    private static func isID(_ id: String) -> Bool {
        id.wholeMatch(of: /[A-Za-z0-9_-]{1,128}/) != nil
    }
}

/// Keep explicit Off distinct from a missing preference. For an original MP4,
/// embedded tracks are usable even if Jellyfin could not export their cues.
public enum DownloadCaptions {
    public static func selected(choice: SubtitleChoice?, saved: [SubtitleTrack], original: [SubtitleTrack]) -> SubtitleTrack? {
        let embedded = original.filter(\.isEmbeddedInMP4)
        let tracks = embedded + saved.filter { saved in !embedded.contains { $0.index == saved.index } }
        if let resolved = choice?.resolve(in: tracks) {
            return tracks.first { $0.index == resolved }
        }
        return tracks.first(where: \.isDefault) ?? tracks.first(where: \.isForced)
    }

    /// Prefer a unique language match. An exact track position is useful for
    /// multiple variants of one language only when the track lists agree.
    public static func nativeIndex(track: SubtitleTrack, original: [SubtitleTrack], languages: [String?]) -> Int? {
        let embedded = original.filter(\.isEmbeddedInMP4)
        guard let index = embedded.firstIndex(where: { $0.index == track.index }) else { return nil }
        func code(_ value: String?) -> String? {
            value.flatMap { Locale.Language(identifier: $0).languageCode?.identifier(.alpha3) }
        }
        let language = code(track.language)
        let matches = languages.indices.filter { language != nil && code(languages[$0]) == language }
        if matches.count == 1 && embedded.filter({ code($0.language) == language }).count == 1 { return matches.first }
        guard languages.count == embedded.count,
              zip(embedded, languages).allSatisfy({ code($0.language) == code($1) }) else { return nil }
        return index
    }
}
