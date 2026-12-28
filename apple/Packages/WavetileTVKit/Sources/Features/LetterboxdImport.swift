#if os(iOS)
import Foundation
import VideoLibrary
import ZIPFoundation

nonisolated enum LetterboxdImport {
    enum Failure: Error { case invalid }
    private static let limit = 10 * 1024 * 1024

    @concurrent static func load(_ url: URL, movies: [VideoItem]) async throws -> [String: Double] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard let size, size <= 50 * 1024 * 1024 else { throw Failure.invalid }
        var data = Data()
        if url.pathExtension.lowercased() == "zip" {
            let archive = try Archive(url: url, accessMode: .read)
            guard let entry = archive.first(where: {
                $0.type == .file && $0.path.split(separator: "/").last == "ratings.csv"
                    && !$0.path.contains("deleted/") && !$0.path.contains("__MACOSX")
            }), entry.uncompressedSize <= limit else { throw Failure.invalid }
            let crc = try archive.extract(entry) { chunk in
                guard data.count + chunk.count <= limit else { throw Failure.invalid }
                data.append(chunk)
            }
            guard crc == entry.checksum else { throw Failure.invalid }
        } else {
            guard size <= limit else { throw Failure.invalid }
            data = try Data(contentsOf: url)
        }
        guard let csv = String(data: data, encoding: .utf8) else { throw Failure.invalid }
        return try match(csv, movies: movies)
    }

    static func normalize(_ name: String) -> String {
        var words = name.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased().replacingOccurrences(of: "&", with: " and ")
            .filter { $0 != "'" && $0 != "’" }.split { !$0.isLetter && !$0.isNumber }
        if let first = words.first, ["the", "a", "an"].contains(String(first)), words.count > 1 { words.removeFirst() }
        return words.joined(separator: " ")
    }

    static func match(_ csv: String, movies: [VideoItem]) throws -> [String: Double] {
        var ratings: [String: [(year: Int, score: Double)]] = [:]
        var header: [String]?
        var fields: [String] = []
        var field = ""
        var quoted = false
        var characters = csv.makeIterator()
        var current = characters.next()
        var rows = 0
        while let c = current {
            current = characters.next()
            if c == "\"" {
                if quoted && current == "\"" { field.append(c); current = characters.next() }
                else { quoted.toggle() }
            } else if !quoted && (c == "," || c.isNewline) {
                fields.append(field)
                field = ""
                guard fields.count <= 32 else { throw Failure.invalid }
                if c == "," { continue }
            } else if c != "\u{feff}" { field.append(c) }
            guard field.utf8.count <= 4096 else { throw Failure.invalid }
            if current == nil && !field.isEmpty { fields.append(field) }
            else if quoted || !c.isNewline { continue }
            defer { fields.removeAll(keepingCapacity: true) }
            rows += 1
            guard rows <= 20001 else { throw Failure.invalid }
            guard let header else { header = fields; continue }
            func value(_ key: String) -> String {
                guard let index = header.firstIndex(of: key), fields.indices.contains(index) else { return "" }
                return fields[index]
            }
            let title = normalize(value("Name"))
            guard !title.isEmpty, let year = Int(value("Year")), (1870...2100).contains(year),
                  let score = Double(value("Rating")), (0.5...5).contains(score), (score * 2).rounded() == score * 2 else { continue }
            ratings[title, default: []].append((year, score))
        }
        guard !quoted, !ratings.isEmpty else { throw Failure.invalid }
        var result: [String: Double] = [:]
        var conflicts = Set<String>()
        for movie in movies where movie.kind == .movie {
            guard let id = movie.tmdb, let year = movie.year, (1870...2200).contains(year) else { continue }
            let names = Set([movie.name, movie.originalTitle].compactMap { $0 }.map(normalize))
            let choices = names.flatMap { ratings[$0] ?? [] }
            let exact = choices.filter { $0.year == year }
            let candidates = exact.isEmpty && choices.count == 1 ? choices.filter { abs(year - $0.year) == 1 } : exact
            guard candidates.count == 1, let score = candidates.first?.score else { continue }
            if let old = result[id], old != score { conflicts.insert(id) }
            result[id] = score
        }
        return result.filter { !conflicts.contains($0.key) }
    }
}
#endif
