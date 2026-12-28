import CryptoKit
import Foundation

/// The account's download folder: the videos, `index.json` (the records), each saved subtitle
/// track's cues, and progress made offline. In Application Support so the system doesn't clear
/// it, left out of backups (it can be downloaded again), and protected until first unlock.
public struct DownloadFolder: Sendable {
    public let url: URL

    /// `scope` names the server and account; hashed so the folder name says nothing about either.
    public init(scope: String, base: URL? = nil) throws {
        let root = try base ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        url = root.appending(path: "Downloads", directoryHint: .isDirectory).appending(path: Self.hashed(scope), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = url
        try? folder.setResourceValues(values)
    }

    static func hashed(_ scope: String) -> String {
        SHA256.hash(data: Data(scope.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    public func file(_ record: DownloadRecord) -> URL {
        url.appending(path: record.fileName)
    }

    /// The finished file, if it's really there.
    public func existingFile(_ record: DownloadRecord) -> URL? {
        let file = file(record)
        return record.isFinished && FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) ? file : nil
    }

    // MARK: Records

    public func readRecords() -> [DownloadRecord] {
        guard let data = try? Data(contentsOf: url.appending(path: "index.json")),
              let entries = try? JSONDecoder().decode([Lenient<DownloadRecord>].self, from: data) else { return [] }
        // One per item, in case of damage.
        var seen = Set<String>()
        return entries.compactMap(\.value).filter { seen.insert($0.id).inserted }
    }

    public func writeRecords(_ records: [DownloadRecord]) {
        write(records, "index.json")
    }

    // MARK: Cues

    public func writeCues(_ cues: [Cue], itemID: String, index: Int) {
        guard let name = cuesName(itemID, index) else { return }
        write(cues, name)
    }

    public func readCues(itemID: String, index: Int) -> [Cue] {
        guard let name = cuesName(itemID, index), let data = try? Data(contentsOf: url.appending(path: name)),
              data.count <= 4 * Cues.maxFile, let cues = try? JSONDecoder().decode([Cue].self, from: data) else { return [] }
        return cues.prefix(Cues.maxCues).filter {
            $0.start >= 0 && $0.end > $0.start && $0.end <= Cues.maxSeconds && $0.text.count <= Cues.maxText + Cues.maxLines
        }.sorted { $0.start < $1.start }
    }

    private func cuesName(_ itemID: String, _ index: Int) -> String? {
        guard itemID.wholeMatch(of: /[A-Za-z0-9-]{1,64}/) != nil, (0...1000).contains(index) else { return nil }
        return "\(itemID).\(index).cues.json"
    }

    // MARK: Progress made offline

    public func readPending() -> [PendingProgress] {
        guard let data = try? Data(contentsOf: url.appending(path: "pending.json")),
              let list = try? JSONDecoder().decode([PendingProgress].self, from: data) else { return [] }
        return list.filter { $0.id.wholeMatch(of: /[A-Za-z0-9_-]{1,128}/) != nil && $0.seconds.isFinite && $0.seconds >= 0 }
    }

    public func writePending(_ list: [PendingProgress]) {
        write(list, "pending.json")
    }

    // MARK: Removing

    /// The item's video and cues.
    public func remove(_ record: DownloadRecord) {
        try? FileManager.default.removeItem(at: file(record))
        for track in record.subtitles {
            if let name = cuesName(record.id, track.index) { try? FileManager.default.removeItem(at: url.appending(path: name)) }
        }
    }

    /// Files nothing points to (a download removed while it finished), so space isn't lost.
    public func removeStrays(keeping records: [DownloadRecord]) {
        let kept = Set(records.map(\.fileName)).union(["index.json", "pending.json"])
        let cues = Set(records.flatMap { record in record.subtitles.compactMap { cuesName(record.id, $0.index) } })
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false)) else { return }
        for name in names where !kept.contains(name) && !cues.contains(name) {
            try? FileManager.default.removeItem(at: url.appending(path: name))
        }
    }

    /// Sign-out.
    public func removeEverything() {
        try? FileManager.default.removeItem(at: url)
    }

    /// Space the phone can give to this app, or nil when it won't say.
    public func freeBytes() -> Int64? {
        #if os(iOS)
        (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
        #else
        // Apple TV doesn't download (its storage can be purged at any time).
        nil
        #endif
    }

    private func write(_ value: some Encodable, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Decodes what it can: a damaged entry is dropped, not the whole list.
struct Lenient<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
}
