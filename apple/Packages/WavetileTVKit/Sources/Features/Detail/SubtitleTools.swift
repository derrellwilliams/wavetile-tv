import DesignSystem
import JellyfinKit
import SwiftUI
import VideoLibrary
import VideoPlayback

struct SubtitleTools: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var store
    @Environment(DownloadsStore.self) private var downloads
    @Environment(\.theme) private var theme
    let item: VideoItem
    let model: ItemDetailModel?
    @State private var language = "eng"
    @State private var results: [SubtitleResult] = []
    @State private var message = ""
    @State private var busy = false
    @State private var offset = 0.0
    @State private var selected: SubtitleChoice?
    private let choices = SubtitleChoices()
    private let languages = ["eng", "spa", "fre", "ger", "ita", "por", "dut", "swe", "pol", "rus", "jpn", "kor", "chi", "ara", "hin"]

    var body: some View {
        NavigationStack {
            #if os(iOS)
            SettingsForm { sections }
                .navigationTitle("Subtitle Options")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
            #else
            List { sections }
                .frame(maxWidth: theme.tv.measure)
                .navigationTitle("Subtitle Options")
            #endif
        }
        .onAppear {
            selected = choices.choice(for: item.id) ?? item.seriesID.flatMap(choices.choice(for:))
            offset = CaptionSettings.offset(for: item.id)
        }
    }

    @ViewBuilder private var sections: some View {
        Section("This Title") {
            Picker("Subtitles", selection: Binding(get: { selected }, set: { value in
                selected = value
                choices.save(value, for: item.id)
            })) {
                Text("Default").tag(SubtitleChoice?.none)
                Text("Off").tag(Optional(SubtitleChoice.off))
                if case let .language(code) = selected { Text(languageName(code)).tag(selected) }
                ForEach(item.subtitles) { track in
                    Text(track.menuLabel).tag(Optional(SubtitleChoice.track(track.index)))
                }
            }
            Text(String(format: "Timing %+.1f s", offset))
            Button("0.1 s Earlier") { adjust(-1) }.disabled(offset <= -10)
            Button("0.1 s Later") { adjust(1) }.disabled(offset >= 10)
            Button("Use Settings Timing") {
                UserDefaults.standard.removeObject(forKey: CaptionSettings.offsetKey + "." + item.id)
                offset = CaptionSettings.offset
            }
        }
        Section {
            Picker("Language", selection: $language) {
                ForEach(languages, id: \.self) { Text(languageName($0)).tag($0) }
            }
            .onChange(of: language) { results = []; message = "" }
            Button("Search for Subtitles") {
                busy = true
                Task { await search() }
            }
            if busy { ProgressView().accessibilityLabel("Contacting Jellyfin") }
            if !message.isEmpty { Text(message) }
            ForEach(results) { result in
                Button {
                    busy = true
                    Task { await install(result) }
                } label: {
                    VStack(alignment: .leading) {
                        Text(result.name)
                        Text("Download · " + result.detail).textStyle(.itemMetadata)
                    }
                }
            }
        } header: { Text("Search Jellyfin") }
          footer: { Text("Choosing a result adds it to this title on your server.") }
        .disabled(busy)
    }

    private func adjust(_ steps: Int) {
        offset = (offset * 10 + Double(steps)).rounded() / 10
        UserDefaults.standard.set(offset, forKey: CaptionSettings.offsetKey + "." + item.id)
    }

    private func search() async {
        defer { busy = false }
        results = []
        message = ""
        #if DEBUG
        if store.isSample { message = "Sign in to search for subtitles."; return }
        #endif
        do {
            results = try await store.api.findSubtitles(for: item.id, language: language)
            if results.isEmpty { message = "No results. Try another language or check your Jellyfin subtitle provider." }
        } catch { message = LibraryClient.subtitleError(error) }
    }

    private func install(_ result: SubtitleResult) async {
        defer { busy = false }
        let before = Set(item.subtitles.map(\.index))
        do {
            try await store.api.installSubtitle(result, for: item.id)
            results = []
            await model?.load()
            guard let full = model?.item, let track = full.subtitles.first(where: { !before.contains($0.index) && $0.isExternal }) else {
                message = "Added to Jellyfin. Reopen this page after the server refreshes the tracks."
                return
            }
            choices.save(.track(track.index), for: item.id)
            selected = .track(track.index)
            message = "Added and selected for playback."
            #if os(iOS)
            if downloads.record(item.id)?.isFinished == true, !(await downloads.addSubtitle(track, to: full)) {
                message = "Added to Jellyfin. Couldn’t save a copy for offline playback."
            }
            #endif
        } catch { message = LibraryClient.subtitleError(error) }
    }
}
