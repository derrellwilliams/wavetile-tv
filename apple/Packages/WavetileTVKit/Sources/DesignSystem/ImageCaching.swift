import Foundation
import Nuke

/// Image pipeline with a persistent on-disk cache, so artwork for downloads shows offline
/// and scrolling never re-downloads art. Call once at launch, before any image loads.
public enum ImageCaching {
    /// Idempotent: replacing the shared pipeline while requests are in flight would orphan them.
    @MainActor public static func configure() {
        guard !isConfigured else { return }
        isConfigured = true
        var configuration = ImagePipeline.Configuration.withDataCache(
            name: "com.derrellwilliams.wavetiletv.artwork",
            sizeLimit: 1024 * 1024 * 1024
        )
        configuration.isProgressiveDecodingEnabled = false
        // Images need no sign-in, so no cookies go to or from the server for them.
        let session = URLSessionConfiguration.default
        session.urlCache = nil
        session.httpCookieAcceptPolicy = .never
        session.httpShouldSetCookies = false
        configuration.dataLoader = DataLoader(configuration: session)
        ImagePipeline.shared = ImagePipeline(configuration: configuration)
    }

    /// Removes all cached artwork, in memory and on disk (sign out: it belongs to that account).
    @MainActor public static func removeAll() {
        ImagePipeline.shared.cache.removeAll()
    }

    @MainActor private static var isConfigured = false


    /// Prefetchers in flight; each is released when it finishes (deallocating one cancels its work).
    @MainActor private static var active: [ObjectIdentifier: ImagePrefetcher] = [:]

    /// Warms the disk cache (e.g. artwork sizes used by a download).
    @MainActor public static func prefetch(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let prefetcher = ImagePrefetcher(pipeline: .shared, destination: .diskCache)
        let id = ObjectIdentifier(prefetcher)
        active[id] = prefetcher
        prefetcher.didComplete = { active[id] = nil }
        prefetcher.startPrefetching(with: urls)
    }
}
