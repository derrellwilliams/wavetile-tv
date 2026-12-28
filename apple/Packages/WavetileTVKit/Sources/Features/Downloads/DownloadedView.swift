#if os(iOS)
import DesignSystem
import SwiftUI
import VideoDownloads
import VideoLibrary

/// The Downloads tab: everything saved to the phone, films alone and a show's episodes together,
/// with progress while they download. A tap plays a finished one, with or without a connection.
struct DownloadedView: View {
    @Environment(\.theme) private var theme
    @Environment(DownloadsStore.self) private var downloads
    @Binding var path: NavigationPath
    let reselects: Int
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var confirmRemoveAll = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    OfflineNotice(gap: theme.spacing.md)
                    let groups = downloads.groups
                    if groups.isEmpty {
                        EmptyPrompt("Nothing Downloaded Yet", message: "Download a movie or episode from its page, or a whole season from a show’s More menu, to watch without a connection.")
                            .padding(.top, theme.grid.headSpace)
                    } else {
                        Text(summary)
                            .textStyle(.itemMetadata)
                            .foregroundStyle(theme.palette.textSecondary)
                            .padding(.horizontal, theme.spacing.screenInset)
                        ForEach(groups) { group in
                            DownloadGroupSection(group: group)
                                .padding(.top, theme.grid.sectionSpace)
                        }
                    }
                }
                .padding(.bottom, theme.grid.tailSpace)
            }
            .onTabReselect(reselects, path: $path, scrollPosition: $scrollPosition)
            .themedBackground()
            .animatesConnectivity()
            .animation(theme.motion.smooth, value: downloads.records.map(\.id))
            .navigationTitle("Downloads")
            .tabRootChrome {
                Menu {
                    Button("Remove All Downloads", glyph: .trash, role: .destructive) { confirmRemoveAll = true }
                        .disabled(downloads.records.isEmpty)
                } label: {
                    TintedBarIcon("More", glyph: .more)
                }
                .accessibilityLabel("More")
            }
            .confirmationDialog("Remove all downloads?", isPresented: $confirmRemoveAll, titleVisibility: .visible) {
                Button("Remove All", role: .destructive) { downloads.removeAll() }
            } message: {
                Text("You can download them again anytime.")
            }
            .routeDestinations(path: $path)
        }
    }

    /// "3 downloaded · 6.1 GB · 48 GB free".
    private var summary: String {
        let done = downloads.records.filter(\.isFinished).count
        var parts = ["\(done) downloaded", DownloadRules.sizeText(downloads.usedBytes)]
        let waiting = downloads.records.count - done
        if waiting > 0 { parts.append("\(waiting) to go") }
        if let free = downloads.freeBytes { parts.append("\(DownloadRules.sizeText(free)) free") }
        return parts.joined(separator: " · ")
    }
}

/// A film, or one show's saved episodes under its name.
private struct DownloadGroupSection: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    let group: DownloadGroup

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.lg) {
            if group.seriesID != nil, let first = group.entries.first {
                showTitle(first.item)
            }
            ForEach(group.entries) { DownloadRow(record: $0) }
        }
        .padding(.horizontal, theme.spacing.screenInset)
    }

    @ViewBuilder private func showTitle(_ episode: VideoItem) -> some View {
        let name = episode.seriesName ?? "Episodes"
        if let show = store.shows?.first(where: { $0.id == episode.seriesID }) {
            NavigationLink(value: Route.item(show)) { ShelfTitle(name) }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the show")
        } else {
            ShelfTitle(name)
        }
    }
}

/// One saved film or episode: its still, name and where the download stands. A tap plays it
/// once it's here; the long-press menu has the rest.
private struct DownloadRow: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    @Environment(DownloadsStore.self) private var downloads
    @Environment(\.actions) private var actions
    let record: DownloadRecord

    var body: some View {
        let item = store.current(record.item)
        Button {
            if record.isFinished { actions.play(item, false) }
        } label: {
            HStack(alignment: .top, spacing: theme.grid.gutter) {
                StillTile(title: "", artwork: store.artwork(item.still ?? item.backdrop ?? item.poster, maxPixelWidth: ArtPixels.still), progress: progress(item))
                    .gridSpan(theme.grid.largeCover)
                    .overlay(alignment: .topTrailing) { WatchedMark(item: item) }
                VStack(alignment: .leading, spacing: theme.spacing.xs) {
                    Text(item.kind == .episode ? item.name : item.title)
                        .textStyle(.itemTitle)
                        .foregroundStyle(theme.palette.textPrimary)
                        .lineLimit(2)
                    if let code = item.kind == .episode ? item.episodeCode : item.year.map(String.init) {
                        Text(code)
                            .textStyle(.itemMetadata)
                            .foregroundStyle(theme.palette.textSecondary)
                    }
                    HStack(alignment: .center, spacing: theme.spacing.xs) {
                        if !record.isFinished {
                            DownloadIcon(state: DownloadIndicator(record), size: theme.artwork.rowStatusIcon)
                                .foregroundStyle(theme.palette.accent)
                        }
                        Text(DownloadStatus.text(record))
                            .textStyle(.itemMetadata)
                            .foregroundStyle(theme.palette.textSecondary)
                            .lineLimit(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if record.isFinished {
                Button(item.progress == nil && record.position == nil ? "Play" : "Resume", glyph: .play) { actions.play(item, false) }
            }
            NavigationLink(value: Route.item(item)) { Label("Go to Page", glyph: .more) }
            if record.state == .failed {
                Button("Try Again", glyph: .skipForward) { downloads.retry(record.id) }
            }
            Button(record.isFinished ? "Remove Download" : "Cancel Download", glyph: .trash, role: .destructive) {
                downloads.remove(record.id)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(record.isFinished ? "Plays it" : "")
    }

    /// How far through, from the server or from watching here offline.
    private func progress(_ item: VideoItem) -> Double? {
        if let position = record.position, let ticks = item.runTimeTicks, ticks > 0 {
            return position / (Double(ticks) / 10_000_000)
        }
        return item.progress
    }
}
#endif
