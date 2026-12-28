import Foundation
import JellyfinKit
import Observation
import VideoLibrary

@Observable
final class LetterboxdStore {
    private static let record = "9dd2fcf167ac42ee953cc49f76d53730"
    private let api: LibraryClient
    private let key: String
    private var ids = [String]()
    private var movieIDs = [String: String]()
    private var scores = [String: Score]()
    private var mine = [String: Double]()
    private var history = LetterboxdHistory()
    private var signedOut = false
    private var dirty = false
    private var nextFeed = Date.distantPast
    private(set) var username = ""
    private(set) var feedMessage = ""
    private var unsavedImport = false
    private var pauseUntil: Double = 0
    private var nextSync = Date.distantPast
    private var wanted: String?
    private var missing = 0
    private(set) var syncFailed = false
    var message = ""
    var enabled: Bool {
        didSet { UserDefaults.standard.set(!enabled, forKey: key + ".off") }
    }

    struct Score: Codable {
        let rating: Double?
        let at: Double
        func due(_ now: Double) -> Bool {
            now - at >= (rating == nil ? 1 : 30) * 86400000 || at > now
        }
    }

    init(api: LibraryClient, scope: String) {
        self.api = api
        let key = "letterboxd." + scope
        self.key = key
        let defaults = UserDefaults.standard
        // Checked again on read: it goes into a letterboxd.com address.
        username = defaults.string(forKey: key + ".username").flatMap { $0.wholeMatch(of: /[A-Za-z0-9_]{1,40}/) != nil ? $0 : nil } ?? ""
        nextFeed = defaults.object(forKey: key + ".nextFeed") as? Date ?? .distantPast
        dirty = defaults.bool(forKey: key + ".dirty")
        enabled = !defaults.bool(forKey: key + ".off")
        pauseUntil = defaults.double(forKey: key + ".pause")
        if let data = defaults.data(forKey: key + ".scores"),
           let cached = try? JSONDecoder().decode([String: Score].self, from: data) {
            scores = cached.filter { $0.value.rating.map { (0.5...5).contains($0) } ?? true }
        }
        unsavedImport = defaults.bool(forKey: key + ".pending")
        if let data = defaults.data(forKey: key + ".history"), let saved = LetterboxdHistory.checked(data) { history = saved }
        mine = Self.personal(defaults.string(forKey: key + ".mine"))
    }

    func signOut() {
        signedOut = true
        for suffix in ["mine", "history", "pending", "username", "nextFeed", "scores", "dirty"] {
            UserDefaults.standard.removeObject(forKey: key + "." + suffix)
        }
        history = LetterboxdHistory()
        mine = [:]
    }

    static func personal(_ raw: String?) -> [String: Double] {
        guard let raw, raw.utf8.count <= 500000,
              let values = try? JSONDecoder().decode([String: Double].self, from: Data(raw.utf8)) else { return [:] }
        return values.filter { $0.key.wholeMatch(of: /[1-9][0-9]{0,8}/) != nil &&
            (0.5...5).contains($0.value) && ($0.value * 2).rounded() == $0.value * 2 }
    }

    func update(_ movies: [VideoItem]) {
        movieIDs.removeAll()
        var seen = Set<String>()
        ids = []
        for movie in movies where movie.kind == .movie {
            guard let id = movie.tmdb, id.wholeMatch(of: /[1-9][0-9]{0,8}/) != nil else { continue }
            movieIDs[movie.id] = id
            if seen.insert(id).inserted { ids.append(id) }
        }
        ids.shuffle() // Avoid walking the same library in lockstep on two devices.
        missing = movies.count - movieIDs.count
        nextSync = .distantPast
    }

    var coverage: String {
        let count = ids.filter { scores[$0]?.rating != nil }.count
        let personal = ids.filter { mine[$0] != nil }.count
        return "\(count) of \(ids.count) films · \(personal) yours" +
            (missing > 0 ? " · \(missing) missing TMDB IDs" : "") +
            (pauseUntil > now ? " · Paused" : "")
    }

    var historySummary: String { "\(history.watched.count) watched · \(history.watchlist.count) on watchlist" }

    func unseen(_ items: [VideoItem]) -> [VideoItem] {
        items.filter { history.watched[$0.tmdb ?? ""] == nil }
    }

    func arrange(_ items: [VideoItem], using arrangement: LibraryArrangement) -> [VideoItem] {
        let snapshot = history
        let values: [String: Double]
        switch arrangement.sort {
        case .letterboxd: values = scores.compactMapValues(\.rating)
        case .personal: values = mine
        case .watchedDate: values = snapshot.watched.compactMapValues { Double($0.replacingOccurrences(of: "-", with: "")) }
        default: values = [:]
        }
        return arrangement.apply(to: items, watched: Set(snapshot.watched.keys), watchlist: snapshot.watchlist, values: values)
    }

    private var now: Double { Date().timeIntervalSince1970 * 1000 }

    func prioritize(_ movie: VideoItem) {
        if movie.kind == .movie { wanted = movie.tmdb ?? movieIDs[movie.id] }
    }

    private func labels(_ item: VideoItem, compact: Bool) -> [String] {
        guard item.kind == .movie, let id = item.tmdb ?? movieIDs[item.id] else { return [] }
        var result = [String]()
        if let rating = scores[id]?.rating {
            result.append((compact ? "LB " : "Letterboxd ") + String(format: "%.1f", rating) + (compact ? "" : "/5"))
        }
        if let rating = mine[id] { result.append(String(format: "You %.1f", rating)) }
        if !compact {
            if let date = history.watched[id] { result.append("Watched " + date) }
            if history.watchlist.contains(id) { result.append("Watchlist") }
        }
        return result
    }

    func detail(_ item: VideoItem) -> String? {
        let extra = labels(item, compact: true)
        return extra.isEmpty ? item.detail : ([item.detail].compactMap { $0 } + extra).joined(separator: " · ")
    }

    func facts(_ item: VideoItem) -> [String] {
        let extra = labels(item, compact: false)
        return extra.isEmpty ? item.facts : item.facts.filter { !$0.hasSuffix("/10") } + extra
    }

    #if os(iOS)
    func setFeed(_ name: String) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.isEmpty || value.wholeMatch(of: /[A-Za-z0-9_]{1,40}/) != nil else {
            feedMessage = "Enter a Letterboxd username without @."
            return
        }
        username = value
        nextFeed = .distantPast
        UserDefaults.standard.set(value, forKey: key + ".username")
        UserDefaults.standard.removeObject(forKey: key + ".nextFeed")
        feedMessage = value.isEmpty ? "Feed off." : "Waiting for the next lookup."
    }

    private func refreshFeed() async {
        let user = username
        guard user.wholeMatch(of: /[A-Za-z0-9_]{1,40}/) != nil else { return }
        nextFeed = Date().addingTimeInterval(6 * 3600)
        UserDefaults.standard.set(nextFeed, forKey: key + ".nextFeed")
        do {
            let (status, xml) = try await LetterboxdClient.page(user + "/rss")
            guard !signedOut, username == user, !Task.isCancelled else { return }
            if status == 403 || status == 429 {
                pauseUntil = now + 86400000
                UserDefaults.standard.set(pauseUntil, forKey: key + ".pause")
            }
            guard status == 200, xml.contains("<channel>") else { throw URLError(.badServerResponse) }
            let library = Set(ids)
            let latest = LetterboxdClient.recent(xml).filter { library.contains($0.key) }
            let merged = mine.merging(latest) { _, new in new }
            var refreshed = history
            refreshed.refresh(xml, library: library)
            if merged != mine || refreshed != history { try stage(merged, refreshed) }
            feedMessage = "Recent ratings checked."
        } catch { feedMessage = "Couldn’t refresh the feed. Check the username." }
    }

    private func stage(_ ratings: [String: Double], _ updated: LetterboxdHistory) throws {
        let data = try JSONEncoder().encode(updated)
        history = updated
        UserDefaults.standard.set(data, forKey: key + ".history")
        let raw = String(decoding: try JSONEncoder().encode(ratings), as: UTF8.self)
        mine = ratings
        unsavedImport = true
        UserDefaults.standard.set(true, forKey: key + ".pending")
        UserDefaults.standard.set(raw, forKey: key + ".mine")
        nextSync = .distantPast
    }

    func load(_ url: URL, movies: [VideoItem]) async {
        message = "Matching ratings…"
        do {
            let imported = try await LetterboxdImport.library(url, movies: movies)
            guard !signedOut else { return }
            let matched = imported.ratings ?? [:]
            guard !matched.isEmpty || imported.history?.isEmpty == false || imported.watchlist?.isEmpty == false else { message = "No matches. Your previous ratings are unchanged."; return }
            var updated = history
            if let watched = imported.history { updated.watched = watched }
            if let watchlist = imported.watchlist { updated.watchlist = watchlist }
            try stage(matched.isEmpty ? mine : matched, updated)
            nextFeed = .distantPast
            message = "Matched \(mine.count) ratings. Waiting to sync."
            nextSync = .distantPast
        } catch { message = "Couldn’t read ratings. Choose the Letterboxd ZIP or ratings.csv." }
    }
    #endif

    /// Owned by the signed-in view. Cancellation stops the queue on sign-out.
    func run() async {
        while !Task.isCancelled && !signedOut {
            if !ids.isEmpty {
                if Date() >= nextSync { await sync() }
                #if os(iOS)
                if !username.isEmpty && Date() >= nextFeed && now >= pauseUntil && !syncFailed && !Task.isCancelled {
                    await refreshFeed()
                    do { try await Task.sleep(for: .seconds(4)) } catch { return }
                    continue
                }
                #endif
                if enabled && now >= pauseUntil && !Task.isCancelled {
                    let time = now
                    let due = { (id: String) in self.scores[id]?.due(time) ?? true }
                    if let id = wanted.flatMap({ ids.contains($0) && due($0) ? $0 : nil }) ?? ids.first(where: due) {
                        if wanted == id { wanted = nil }
                        await fetch(id)
                    }
                }
            }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
        }
    }

    private func fetch(_ id: String) async {
        do {
            let (status, page) = try await LetterboxdClient.page("tmdb/" + id)
            guard !Task.isCancelled, !signedOut else { return }
            switch status {
            case 403, 429: pauseUntil = now + 86400000
            case 200, 404:
                let rating = LetterboxdClient.rating(page)
                let prior = scores[id]?.rating
                scores[id] = Score(rating: rating ?? prior, at: now - (rating == nil && prior != nil ? 29 * 86400000 : 0))
                if !dirty { nextSync = min(nextSync, Date().addingTimeInterval(30)) }
                dirty = true
                UserDefaults.standard.set(true, forKey: key + ".dirty")
                saveScores()
            default: pauseUntil = now + 600000
            }
        } catch {
            guard !Task.isCancelled, !signedOut else { return }
            pauseUntil = now + 600000
        }
        UserDefaults.standard.set(pauseUntil, forKey: key + ".pause")
    }

    private static let maxSharedScores = 19000

    private func saveScores() {
        UserDefaults.standard.set(try? JSONEncoder().encode(scores), forKey: key + ".scores")
    }

    /// Same [TMDB, average, count, milliseconds] rows as LG and Fire.
    private func sync() async {
        nextSync = Date().addingTimeInterval(120)
        do {
            let prefs = try await api.customPreferences(id: Self.record)
            guard !Task.isCancelled, !signedOut else { return }
            // A list this client can't read (malformed or too long) is never overwritten:
            // other devices' scores would be lost.
            var scoresReadable = prefs["lbScores"] == nil
            if let raw = prefs["lbScores"], raw.utf8.count <= 2000000,
               let rows = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [[Any]], rows.count <= 20000 {
                scoresReadable = true
                for row in rows where row.count == 4 {
                    guard let id = row[0] as? String, id.wholeMatch(of: /[1-9][0-9]{0,8}/) != nil,
                          let rating = row[1] as? Double, (0.5...5).contains(rating),
                          let at = row[3] as? Double, at > 0, at <= now,
                          scores[id]?.rating == nil || at > (scores[id]?.at ?? 0) else { continue }
                    scores[id] = Score(rating: rating, at: at)
                }
                saveScores()
            }
            if !unsavedImport, let raw = prefs["lbHistory"], raw.utf8.count <= 1500000,
               let updated = LetterboxdHistory.checked(Data(raw.utf8)), updated != history {
                history = updated
                UserDefaults.standard.set(Data(raw.utf8), forKey: key + ".history")
            }
            if !unsavedImport, let raw = prefs["lbMine"], raw.utf8.count <= 500000 {
                let checked = Self.personal(raw)
                if !checked.isEmpty || raw == "{}" {
                    mine = checked
                    UserDefaults.standard.set(raw, forKey: key + ".mine")
                }
            }
            if dirty || unsavedImport {
                var changes = [String: String]()
                let sendingImport = unsavedImport
                let snapshot = mine
                let savedHistory = history
                if unsavedImport {
                    changes["lbHistory"] = String(decoding: try JSONEncoder().encode(savedHistory), as: UTF8.self)
                    changes["lbMine"] = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
                }
                if dirty && scoresReadable && !ids.isEmpty {
                    // Only library films, newest first, kept under every client's 20000-row limit.
                    let library = Set(ids)
                    let rows: [[Any]] = scores
                        .compactMap { id, entry in entry.rating.map { (id: id, rating: $0, at: entry.at) } }
                        .filter { library.contains($0.id) }
                        .sorted { $0.at > $1.at }
                        .prefix(Self.maxSharedScores)
                        .map { [$0.id, $0.rating, NSNull(), $0.at] }
                    changes["lbScores"] = String(decoding: try JSONSerialization.data(withJSONObject: rows), as: UTF8.self)
                }
                if !changes.isEmpty { try await api.mergeCustomPreferences(changes, id: Self.record) }
                guard !signedOut else { return }
                if changes["lbScores"] != nil {
                    dirty = false
                    UserDefaults.standard.set(false, forKey: key + ".dirty")
                }
                if sendingImport && history == savedHistory && mine == snapshot {
                    unsavedImport = false
                    UserDefaults.standard.set(false, forKey: key + ".pending")
                    message = "Synced \(mine.count) ratings."
                }
            }
            syncFailed = false
        } catch { syncFailed = true }
    }
}
