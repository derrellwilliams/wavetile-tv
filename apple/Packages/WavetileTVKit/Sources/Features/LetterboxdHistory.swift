import Foundation

/// Only library IDs and dates are shared. Titles and diary text stay in the export.
nonisolated struct LetterboxdHistory: Codable, Equatable, Sendable {
    var watched = [String: String]()
    var watchlist = Set<String>()

    static func validDate(_ value: String) -> Bool {
        guard value.wholeMatch(of: /[12][0-9]{3}-[01][0-9]-[0-3][0-9]/) != nil else { return false }
        let parts = value.split(separator: "-").compactMap { Int($0) }
        let calendar = Calendar(identifier: .gregorian)
        return DateComponents(calendar: calendar, year: parts[0], month: parts[1], day: parts[2]).isValidDate
    }

    static func checked(_ data: Data) -> Self? {
        guard data.count <= 1500000, let history = try? JSONDecoder().decode(Self.self, from: data),
              history.watched.count <= 20000, history.watchlist.count <= 20000,
              history.watched.allSatisfy({ $0.key.wholeMatch(of: /[1-9][0-9]{0,8}/) != nil && validDate($0.value) }),
              history.watchlist.allSatisfy({ $0.wholeMatch(of: /[1-9][0-9]{0,8}/) != nil }) else { return nil }
        return history
    }

    mutating func refresh(_ xml: String, library: Set<String>) {
        for entry in xml.components(separatedBy: "<item>").dropFirst().prefix(100) {
            guard let end = entry.range(of: "</item>") else { continue }
            let block = entry[..<end.lowerBound]
            guard let movie = block.firstMatch(of: #/<tmdb:movieId>([1-9][0-9]{0,8})</tmdb:movieId>/#),
                  let date = block.firstMatch(of: #/<letterboxd:watchedDate>([0-9-]{10})</letterboxd:watchedDate>/#) else { continue }
            let id = String(movie.1), day = String(date.1)
            guard library.contains(id), Self.validDate(day), day > (watched[id] ?? "") else { continue }
            watched[id] = day
            watchlist.remove(id)
        }
    }
}
