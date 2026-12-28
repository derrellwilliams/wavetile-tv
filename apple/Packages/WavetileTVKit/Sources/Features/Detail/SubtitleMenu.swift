#if os(iOS)
import DesignSystem
import SwiftUI
import VideoLibrary
import VideoPlayback

/// Which subtitles a film or episode starts with. Kept for the film; for an episode, the
/// language is kept for its show too, since each episode numbers its tracks differently.
/// Picture tracks say they re-encode the video.
struct SubtitleMenu: View {
    @Environment(\.theme) private var theme
    let item: VideoItem
    @State private var choice: SubtitleChoice?
    private let choices = SubtitleChoices()

    var body: some View {
        if !item.subtitles.isEmpty {
            Menu {
                Button("Default") { set(nil) }
                Button("Off") { set(.off) }
                Section {
                    ForEach(item.subtitles) { track in
                        Button(track.menuLabel) { set(.track(track.index)) }
                    }
                }
            } label: {
                HStack(spacing: theme.spacing.xs) {
                    Text("Subtitles: \(choice?.describe(in: item.subtitles) ?? "Default")")
                    Glyph.dismiss.image
                }
                .textStyle(.itemMetadata)
                .foregroundStyle(theme.palette.accent)
                .frame(minHeight: theme.grid.minTapTarget)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, theme.spacing.screenInset)
            .onAppear { choice = choices.choice(for: item.id) ?? item.seriesID.flatMap(choices.choice(for:)) }
        }
    }

    private func set(_ new: SubtitleChoice?) {
        choice = new
        choices.save(new, for: item.id)
        guard let seriesID = item.seriesID else { return }
        switch new {
        case let .track(index):
            if let language = item.subtitles.first(where: { $0.index == index })?.language { choices.save(.language(language.lowercased()), for: seriesID) }
        case .off: choices.save(.off, for: seriesID)
        default: choices.save(nil, for: seriesID)
        }
    }
}
#endif
