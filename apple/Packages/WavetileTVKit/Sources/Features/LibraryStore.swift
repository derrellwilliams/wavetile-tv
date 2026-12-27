import DesignSystem
import Foundation
import JellyfinKit
import Observation
import VideoLibrary

/// The signed-in user's library.
@Observable
final class LibraryStore {
    let api: LibraryClient
    /// The account's profile picture; nil without one.
    private(set) var avatarURL: URL?

    init(session: ServerSession, token: String, auth: AuthService) {
        api = LibraryClient(session: session, token: token, auth: auth)
    }

    /// At launch and on return to the app. A failed check (offline) keeps the last picture.
    func loadAccount() async {
        // Assigned even when nil, so a picture removed on the server disappears.
        guard let url = try? await api.avatarURL() else { return }
        avatarURL = url
    }

    /// `maxPixelWidth` should be about the drawn width × the screen's scale.
    func artwork(_ art: Art?, maxPixelWidth: Int) -> ArtworkSource {
        .url(api.artworkURL(art, maxPixelWidth: maxPixelWidth))
    }
}
