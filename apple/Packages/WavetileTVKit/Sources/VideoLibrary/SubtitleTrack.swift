import Foundation
import JellyfinKit

/// A subtitle track as the menus show it (`src/subtitles/tracks.ts`).
public struct SubtitleTrack: Identifiable, Hashable, Sendable, Codable {
    /// The server's stream number.
    public let index: Int
    public let label: String
    public let language: String?
    public let isForced: Bool
    public let isSDH: Bool
    public let isExternal: Bool
    public let isDefault: Bool
    /// A text format the player can show from the stream's manifest; otherwise a picture the
    /// server must burn into the video.
    public let isText: Bool
    /// Text the player reads straight from an MP4 (mov_text), with no help from the server.
    public let isEmbeddedInMP4: Bool

    public var id: Int { index }

    public init(index: Int, label: String, language: String?, isForced: Bool, isSDH: Bool, isExternal: Bool, isDefault: Bool, isText: Bool, isEmbeddedInMP4: Bool) {
        self.index = index
        self.label = label
        self.language = language
        self.isForced = isForced
        self.isSDH = isSDH
        self.isExternal = isExternal
        self.isDefault = isDefault
        self.isText = isText
        self.isEmbeddedInMP4 = isEmbeddedInMP4
    }

    /// "· re-encodes video" is the price of picture subtitles; the menu says so.
    public var menuLabel: String { isText ? label : "\(label) · re-encodes video" }

    package static func from(_ streams: [MediaStream]) -> [SubtitleTrack] {
        var tracks: [SubtitleTrack] = []
        for stream in streams.prefix(300) where stream.type == .subtitle {
            guard let index = stream.index, (0...1000).contains(index), tracks.count < 100 else { continue }
            let language = Checked.text(stream.language, max: 12)
            let tags = (forced: stream.isForced == true, sdh: stream.isHearingImpaired == true,
                        external: stream.isExternal == true, isDefault: stream.isDefault == true)
            tracks.append(SubtitleTrack(
                index: index,
                label: label(Checked.text(stream.displayTitle, max: 80), language, tags, fallback: "Track \(tracks.count + 1)"),
                language: language,
                isForced: tags.forced, isSDH: tags.sdh, isExternal: tags.external, isDefault: tags.isDefault,
                isText: stream.isTextSubtitleStream == true,
                isEmbeddedInMP4: stream.isExternal != true && stream.codec?.lowercased() == "mov_text"
            ))
        }
        return tracks
    }

    /// The server's title (or the language), plus Forced / SDH / External / Default when it doesn't say so.
    static func label(_ title: String?, _ language: String?, _ tags: (forced: Bool, sdh: Bool, external: Bool, isDefault: Bool), fallback: String) -> String {
        let base = title ?? language.map(languageName) ?? fallback
        let lower = base.lowercased()
        var extra: [String] = []
        if tags.forced, !lower.contains("forced") { extra.append("Forced") }
        if tags.sdh, !lower.contains("sdh"), !lower.contains("hearing") { extra.append("SDH") }
        if tags.external, !lower.contains("external") { extra.append("External") }
        if tags.isDefault, !lower.contains("default") { extra.append("Default") }
        return extra.isEmpty ? base : "\(base) · \(extra.joined(separator: " · "))"
    }
}

public func languageName(_ code: String) -> String {
    Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code.uppercased()
}

