#if os(iOS)
import DesignSystem
import SwiftUI
import VideoLibrary
import VideoPlayback

/// One playback only. The ordinary Play button still prefers a saved file.
struct StreamingOptions: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let item: VideoItem
    let play: (PlanOptions) -> Void
    @State private var versions = [MediaVersion]()
    @State private var selected = 0
    @State private var audio: Int?
    @State private var subtitle: Int?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        NavigationStack {
            Group {
                if versions.indices.contains(selected) {
                    controls(versions[selected])
                } else if failed {
                    VStack {
                        Text("Couldn’t load playback options.")
                        Button("Try Again") { attempt += 1 }
                    }
                } else { LoadingMark() }
            }
            .navigationTitle("Stream from Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .task(id: attempt) {
            failed = false
            do {
                let result = try await store.api.streamVersions(itemID: item.id, maxBitrate: PlaybackSettings.maxBitrate)
                guard !Task.isCancelled else { return }
                versions = result
                if let first = result.first { resetTracks(first) } else { failed = true }
            } catch { failed = true }
        }
    }

    private func resetTracks(_ version: MediaVersion) {
        audio = nil
        let choices = SubtitleChoices()
        let saved = choices.choice(for: item.id) ?? item.seriesID.flatMap(choices.choice(for:))
        // Track numbers belong to one version. Carry only the language to another cut.
        let choice: SubtitleChoice?
        if case let .track(index) = saved, version.id != versions.first?.id {
            choice = item.subtitles.first { $0.index == index }?.language.map { .language($0.lowercased()) }
        } else { choice = saved }
        let tracks = version.subtitles
        subtitle = choice?.resolve(in: tracks) ?? tracks.first { $0.isDefault && $0.isText }?.index
            ?? tracks.first { $0.isForced && $0.isText }?.index
    }

    private func controls(_ version: MediaVersion) -> some View {
        SettingsForm {
            Section {
                Picker("Version", selection: $selected) {
                    ForEach(versions.indices, id: \.self) { index in
                        Text(versions[index].label(position: index)).tag(index)
                    }
                }
                .onChange(of: selected) { resetTracks(versions[selected]) }
                if version.audio.count > 1 {
                    Picker("Audio", selection: $audio) {
                        Text("Default").tag(Int?.none)
                        ForEach(version.audio, id: \.self) { Text($0.label).tag(Optional($0.index)) }
                    }
                }
                if !version.subtitles.isEmpty {
                    Picker("Subtitles", selection: $subtitle) {
                        Text("Off").tag(Int?.none)
                        ForEach(version.subtitles, id: \.self) { Text($0.menuLabel).tag(Optional($0.index)) }
                    }
                }
            } footer: {
                Text("Uses your connection even when downloaded. Choose a subtitle here for Picture in Picture or AirPlay.")
            }
            Button(item.resumeSeconds == nil ? "Play Stream" : "Resume Stream") {
                let needsStream = audio != nil || subtitle != nil
                play(PlanOptions(audioIndex: audio, subtitleIndex: subtitle, versionID: version.id,
                                 maxBitrate: PlaybackSettings.maxBitrate, noDirectPlay: needsStream))
                dismiss()
            }
        }
    }
}
#endif
