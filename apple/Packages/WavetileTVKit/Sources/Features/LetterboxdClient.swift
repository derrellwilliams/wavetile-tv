import Foundation

/// Keep the external session independent of Jellyfin credentials, cookies and redirects.
nonisolated final class LetterboxdClient: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        let url = request.url
        completionHandler(url?.scheme == "https" && url?.host == "letterboxd.com" && url?.port == nil ? request : nil)
    }

    static func rating(_ html: String) -> Double? {
        guard let match = html.firstMatch(of: /"ratingValue"\s*:\s*"?([0-9]+(?:\.[0-9]+)?)/),
              let score = Double(match.1), (0.5...5).contains(score) else { return nil }
        return (score * 100).rounded() / 100
    }

    /// RSS lists recent entries first. A later rewatch without stars must not erase a rating.
    static func recent(_ xml: String) -> [String: Double] {
        var values = [String: Double]()
        for entry in xml.components(separatedBy: "<item>").dropFirst().prefix(100) {
            guard let end = entry.range(of: "</item>") else { continue }
            let block = entry[..<end.lowerBound]
            guard let id = block.firstMatch(of: #/<tmdb:movieId>([1-9][0-9]{0,8})</tmdb:movieId>/#)?.1,
                  let stars = block.firstMatch(of: #/<letterboxd:memberRating>([0-5](?:\.[05])?)</letterboxd:memberRating>/#)?.1,
                  let score = Double(stars), (0.5...5).contains(score), values[String(id)] == nil else { continue }
            values[String(id)] = score
        }
        return values
    }

    @concurrent static func page(_ path: String) async throws -> (Int, String) {
        guard let url = URL(string: "https://letterboxd.com/\(path)/") else { throw URLError(.badURL) }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: config, delegate: LetterboxdClient(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { return (status, "") }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 4000000 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return (status, String(decoding: data, as: UTF8.self))
    }
}
