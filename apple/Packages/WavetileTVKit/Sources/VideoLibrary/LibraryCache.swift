import CryptoKit
import Foundation

/// The library as last seen, so screens open at once and work offline. JSON files in Caches,
/// one folder per server and account: only a cache, so the system clearing it (tvOS does) costs a
/// reload and nothing else. Holds what the server lists, never the token.
public struct LibraryCache: Sendable {
    public enum Key: String, Sendable, CaseIterable {
        case movies, shows, collections, favorites, resumable, nextUp, latestMovies, latestShows
    }

    private let folder: URL?

    /// `scope` names the server and account; it's hashed so the folder name says nothing about either.
    public init(scope: String, base: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first) {
        let name = SHA256.hash(data: Data(scope.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        folder = base?.appending(path: "Library", directoryHint: .isDirectory).appending(path: name, directoryHint: .isDirectory)
    }

    public func read(_ key: Key) -> [VideoItem]? {
        guard let url = url(key), let data = try? Data(contentsOf: url) else { return nil }
        // Entries that no longer decode (an older app version, damage) are dropped one by one.
        guard let entries = try? JSONDecoder().decode([Lenient].self, from: data) else { return nil }
        return entries.compactMap(\.item)
    }

    public func write(_ items: [VideoItem], _ key: Key) {
        guard let folder, let url = url(key), let data = try? JSONEncoder().encode(items) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// On sign-out.
    public func clear() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    private func url(_ key: Key) -> URL? {
        folder?.appending(path: "\(key.rawValue).json")
    }

    private struct Lenient: Decodable {
        let item: VideoItem?
        init(from decoder: any Decoder) throws { item = try? VideoItem(from: decoder) }
    }
}
