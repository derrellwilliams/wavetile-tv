import SwiftUI
#if os(iOS)
import UniformTypeIdentifiers
#endif

struct LetterboxdSettings: View {
    @Environment(LibraryStore.self) private var store
    @State private var username = ""
    @State private var picking = false

    var body: some View {
        @Bindable var ratings = store.letterboxd
        Section {
            Toggle("Letterboxd Averages", isOn: $ratings.enabled)
            Text(ratings.coverage)
            #if os(iOS)
            Button("Import Ratings") { picking = true }
                .disabled(store.movies?.isEmpty != false)
                .fileImporter(isPresented: $picking, allowedContentTypes: [.zip, .commaSeparatedText]) { result in
                    guard let url = try? result.get() else { return }
                    Task { await ratings.load(url, movies: store.movies ?? []) }
                }
            if !ratings.message.isEmpty { Text(ratings.message) }
            TextField("Letterboxd username", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onAppear { username = ratings.username }
            Button("Update Recent Ratings") { ratings.setFeed(username) }
                .disabled(username.isEmpty)
            if !ratings.username.isEmpty {
                Button("Turn Off Feed") { username = ""; ratings.setFeed("") }
            }
            if !ratings.feedMessage.isEmpty { Text(ratings.feedMessage) }
            #endif
            if ratings.syncFailed { Text("Can’t sync with Jellyfin. Will retry automatically.") }
        } header: {
            Text("Letterboxd")
        } footer: {
            #if os(iOS)
            Text("Choose your export ZIP or ratings.csv. Matched ratings replace your previous import and sync through your Jellyfin account.")
            #else
            Text("Import your ratings on iPhone using the same Jellyfin account.")
            #endif
        }
    }
}
