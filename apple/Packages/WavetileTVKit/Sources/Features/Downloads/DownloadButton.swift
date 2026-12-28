#if os(iOS)
import DesignSystem
import SwiftUI
import VideoDownloads
import VideoLibrary

/// Where a download stands, for the icon.
enum DownloadIndicator: Equatable {
    case none, waiting, inProgress(Double), done, failed

    init(_ record: DownloadRecord?) {
        switch record?.state {
        case nil: self = .none
        case .done: self = .done
        case .failed: self = .failed
        case .running: self = .inProgress(record?.progress ?? 0)
        case .queued, .paused: self = .waiting
        }
    }
}

/// Download → waiting → progress ring → check, or a warning. `title` is what VoiceOver reads.
struct DownloadIcon: View {
    let state: DownloadIndicator
    /// Nil keeps the glyph's natural size (bar buttons); rows pass a smaller one.
    var size: CGFloat?

    var body: some View {
        Group {
            switch state {
            case .none: glyph(.download)
            case .waiting: ProgressRing(progress: 0).frame(width: size ?? 20, height: size ?? 20)
            case let .inProgress(progress): ProgressRing(progress: progress).frame(width: size ?? 20, height: size ?? 20)
            case .done: glyph(.downloaded)
            case .failed: glyph(.warning)
            }
        }
        .contentTransition(.opacity)
    }

    @ViewBuilder private func glyph(_ glyph: Glyph) -> some View {
        if let size {
            glyph.image.resizable().frame(width: size, height: size)
        } else {
            glyph.image
        }
    }
}

struct ProgressRing: View {
    @Environment(\.theme) private var theme
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(theme.palette.textPrimary.opacity(0.2), lineWidth: theme.artwork.ringWidth)
            Circle()
                .trim(from: 0, to: max(0.04, progress))
                .stroke(theme.palette.accent, style: StrokeStyle(lineWidth: theme.artwork.ringWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(theme.motion.progress, value: progress)
        }
        .accessibilityLabel("\(Int(progress * 100))%")
    }
}

/// The page's download control for a movie or episode: Download, then its progress, then a
/// menu to remove it (or retry, after a failure).
struct DownloadBarButton: View {
    @Environment(DownloadsStore.self) private var downloads
    @Environment(\.actions) private var actions
    let item: VideoItem

    var body: some View {
        let record = downloads.record(item.id)
        Group {
            if let record {
                Menu {
                    Text(DownloadStatus.text(record))
                    if record.state == .failed {
                        Button("Try Again", glyph: .skipForward) { downloads.retry(item.id) }
                    }
                    Button(record.isFinished ? "Remove Download" : "Cancel Download", glyph: .trash, role: .destructive) { downloads.remove(item.id) }
                } label: {
                    TintedBarIcon(DownloadStatus.title(record), icon: DownloadIcon(state: DownloadIndicator(record)))
                }
            } else {
                Button { start() } label: {
                    TintedBarIcon("Download", icon: DownloadIcon(state: .none))
                }
                .requiresServer()
            }
        }
        .accessibilityLabel(record.map(DownloadStatus.title) ?? "Download")
        .sensoryFeedback(.success, trigger: record?.isFinished == true) { _, done in done }
    }

    private func start() {
        Task {
            do { try await downloads.download(item) } catch { actions.showError(error.localizedDescription) }
        }
    }
}

/// Words for a download's state.
enum DownloadStatus {
    static func title(_ record: DownloadRecord) -> String {
        switch record.state {
        case .done: "Downloaded"
        case .running: "Downloading \(Int(record.progress * 100))%"
        case .queued, .paused: "Waiting to Download"
        case .failed: "Download Failed"
        }
    }

    /// "1.8 GB", "Downloading · 640 MB of 1.8 GB", "Waiting", or why it failed.
    static func text(_ record: DownloadRecord) -> String {
        switch record.state {
        case .done:
            return DownloadRules.sizeText(record.bytes)
        case .running:
            let whole = record.total > 0 ? record.total : record.estimate
            let about = record.total > 0 ? "" : "about "
            return "Downloading · \(DownloadRules.sizeText(record.bytes)) of \(about)\(DownloadRules.sizeText(whole))"
        case .queued, .paused:
            return record.note ?? "Waiting"
        case .failed:
            return record.note ?? "Didn’t download"
        }
    }
}
#endif
