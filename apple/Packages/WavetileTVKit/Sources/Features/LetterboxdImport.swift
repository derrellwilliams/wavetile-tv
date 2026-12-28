#if os(iOS)
import Foundation
import VideoLibrary
import ZIPFoundation

nonisolated enum LetterboxdImport {
    enum Failure: Error { case invalid }
    private static let limit = 10 * 1024 * 1024

    struct Library: Sendable {
        var ratings: [String: Double]?
        var history: [String: String]?
        var watchlist: Set<String>?
    }

    @concurrent static func load(_ url: URL, movies: [VideoItem]) async throws -> [String: Double] {
        try await library(url, movies: movies).ratings ?? [:]
    }

    @concurrent static func library(_ url: URL, movies: [VideoItem]) async throws -> Library {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard let size, size <= 50 * 1024 * 1024 else { throw Failure.invalid }
        if url.pathExtension.lowercased() != "zip" {
            guard size <= limit else { throw Failure.invalid }
            return Library(ratings: try match(String(contentsOf: url, encoding: .utf8), movies: movies))
        }
        let archive = try Archive(url: url, accessMode: .read)
        var result = Library()
        var found = Set<String>()
        var diary = [String: String]()
        for (index, entry) in archive.enumerated() {
            guard index < 4096 else { throw Failure.invalid }
            let parts = entry.path.split(separator: "/")
            guard entry.type == .file, let name = parts.last.map(String.init),
                  ["ratings.csv", "watched.csv", "watchlist.csv", "diary.csv"].contains(name),
                  parts.count == 1 || (parts.count == 2 && parts[0].hasPrefix("letterboxd-")) else { continue }
            guard found.insert(name).inserted, entry.uncompressedSize <= limit else { throw Failure.invalid }
            var data = Data()
            let crc = try archive.extract(entry) { chunk in
                guard data.count + chunk.count <= limit else { throw Failure.invalid }
                data.append(chunk)
            }
            guard crc == entry.checksum, let csv = String(data: data, encoding: .utf8) else { throw Failure.invalid }
            switch name {
            case "ratings.csv": result.ratings = try match(csv, movies: movies)
            case "watched.csv": result.history = try rows(csv, movies: movies, field: "Date")
            case "diary.csv": diary = try rows(csv, movies: movies, field: "Watched Date")
            default: result.watchlist = Set(try rows(csv, movies: movies, field: "Date").keys)
            }
        }
        if !diary.isEmpty { result.history = (result.history ?? [:]).merging(diary) { max($0, $1) } }
        return result
    }

    static func normalize(_ name: String) -> String {
        var words = name.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased().replacingOccurrences(of: "&", with: " and ")
            .filter { $0 != "'" && $0 != "’" }.split { !$0.isLetter && !$0.isNumber }
        if let first = words.first, ["the", "a", "an"].contains(String(first)), words.count > 1 { words.removeFirst() }
        return words.joined(separator: " ")
    }

    static func match(_ csv: String, movies: [VideoItem]) throws -> [String: Double] {
        try rows(csv, movies: movies, field: "Rating").compactMapValues(Double.init)
    }

    static func rows(_ csv: String, movies: [VideoItem], field column: String) throws -> [String: String] {
        var ratings: [String: [Int: String]] = [:]
        var ambiguous = Set<String>()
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
                  !value(column).isEmpty else { continue }
            let raw = value(column)
            if column == "Rating" {
                guard let score = Double(raw), (0.5...5).contains(score), (score * 2).rounded() == score * 2 else { continue }
                if ratings[title]?[year] != nil { ambiguous.insert(title) }
            } else if !LetterboxdHistory.validDate(raw) { continue }
            ratings[title, default: [:]][year] = max(raw, ratings[title]?[year] ?? "")
        }
        guard !quoted, let header, header.contains(column), header.contains("Name"), header.contains("Year") else { throw Failure.invalid }
        // Exact years claim films first; a ±1-year match only takes a film nobody else claims.
        var claims: [(id: String, film: String, score: String, exact: Bool)] = []
        for movie in movies where movie.kind == .movie {
            guard let id = movie.tmdb, let year = movie.year, (1870...2200).contains(year) else { continue }
            let names = Set([movie.name, movie.originalTitle].compactMap { $0 }.map(normalize))
            guard names.isDisjoint(with: ambiguous) else { continue }
            let choices = names.flatMap { name in
                (ratings[name] ?? [:]).map { (film: "\(name)\u{1f}\($0.key)", year: $0.key, score: $0.value) }
            }
            let exact = choices.filter { $0.year == year }
            let candidates = exact.isEmpty && choices.count == 1 ? choices.filter { abs(year - $0.year) == 1 } : exact
            guard candidates.count == 1, let pick = candidates.first else { continue }
            claims.append((id: id, film: pick.film, score: pick.score, exact: !exact.isEmpty))
        }
        let exactFilms = Set(claims.filter { $0.exact }.map { $0.film })
        var fallbackIDs: [String: Set<String>] = [:]
        for claim in claims where !claim.exact { fallbackIDs[claim.film, default: []].insert(claim.id) }
        var result: [String: String] = [:]
        var conflicts = Set<String>()
        for claim in claims {
            if !claim.exact, exactFilms.contains(claim.film) || (fallbackIDs[claim.film]?.count ?? 0) > 1 { continue }
            if let old = result[claim.id], old != claim.score { conflicts.insert(claim.id) }
            result[claim.id] = claim.score
        }
        return result.filter { !conflicts.contains($0.key) }
    }
}
#endif
