import Foundation
import Get
import JellyfinAPI

public struct SubtitleResult: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    let exact: Bool
    let machine: Bool
    let downloads: Int

    init?(_ info: RemoteSubtitleInfo) {
        guard let id = info.id, id.wholeMatch(of: /[A-Za-z0-9_~+=:-][A-Za-z0-9_~+=.:-]{0,199}/) != nil else { return nil }
        self.id = id
        name = String((ServerText.nonBlank(info.name) ?? "Subtitles").prefix(120))
        exact = info.isHashMatch == true
        machine = info.isAiTranslated == true || info.isMachineTranslated == true
        downloads = min(1000000000, max(0, info.downloadCount ?? 0))
        detail = [info.format.map { String($0.prefix(10)).uppercased() }, exact ? "File match" : nil,
                  info.isForced == true ? "Forced" : nil, info.isHearingImpaired == true ? "SDH" : nil,
                  machine ? "Machine translated" : nil].compactMap { $0 }.joined(separator: " · ")
    }
}

public extension LibraryClient {
    func findSubtitles(for id: String, language: String) async throws -> [SubtitleResult] {
        guard id.wholeMatch(of: /[0-9a-fA-F-]{32,36}/) != nil, language.wholeMatch(of: /[a-z]{3}/) != nil else { return [] }
        let request = Paths.searchRemoteSubtitles(itemID: id, language: language)
        let results = try await client.send(request).value
        var seen = Set<String>()
        let checked = results.prefix(100).compactMap(SubtitleResult.init).filter { seen.insert($0.id).inserted }
        return Array(checked.sorted {
            if $0.exact != $1.exact { return $0.exact }
            if $0.machine != $1.machine { return !$0.machine }
            return $0.downloads > $1.downloads
        }.prefix(40))
    }

    func installSubtitle(_ result: SubtitleResult, for id: String) async throws {
        guard id.wholeMatch(of: /[0-9a-fA-F-]{32,36}/) != nil else { throw URLError(.badURL) }
        try await client.send(Paths.downloadRemoteSubtitles(itemID: id, subtitleID: result.id))
    }

    static func subtitleError(_ error: Error) -> String {
        if case let APIError.unacceptableStatusCode(code) = error, code == 401 || code == 403 {
            return "Your Jellyfin account needs permission to manage subtitles."
        }
        if error is URLError { return "Can’t reach your server. Check your connection." }
        return "Check that your server has a subtitle provider such as OpenSubtitles configured."
    }
}
