#if os(tvOS)
import AVKit
import DesignSystem
import SwiftUI
import UIKit
import VideoLibrary
import VideoPlayback

/// The player's backdrop on Apple TV: black, with the loading mark or an error. Apple's player
/// is presented over it once there's something to play; it brings Siri Remote scrubbing, the
/// subtitle and audio menus (from the stream's manifest) and frame-rate and range matching.
struct TVPlayerScreen: View {
    @Environment(\.theme) private var theme
    let model: PlayerModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            SystemPlayerHost(presentation: model.presentation, showsPlayer: model.isReady && model.errorMessage == nil, tint: UIColor(theme.palette.accent))
                .frame(width: 0, height: 0)
            if model.isLoading { LoadingMark(size: theme.tv.mark) }
            if let message = model.errorMessage {
                VStack(spacing: theme.spacing.lg) {
                    Text("Can’t Play This").textStyle(.largeTitle)
                    Text(message)
                        .textStyle(.body)
                        .foregroundStyle(theme.palette.textSecondary)
                        .multilineTextAlignment(.center)
                    Button("Close") { model.close() }
                        .buttonStyle(.tvTinted)
                }
                .frame(maxWidth: theme.tv.fieldWidth)
            }
        }
        .onExitCommand { model.close() }
    }
}

/// Presents the model's `AVPlayerViewController` from the backdrop.
private struct SystemPlayerHost: UIViewControllerRepresentable {
    let presentation: PlayerPresentation
    let showsPlayer: Bool
    let tint: UIColor

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        presentation.update(host: host, showsPlayer: showsPlayer, tint: tint)
    }
}

/// Apple's player on Apple TV, owned by the model. Skip Intro, Skip Credits and Next Episode
/// are the player's own contextual action; chapters are its navigation markers.
final class PlayerPresentation: NSObject, AVPlayerViewControllerDelegate {
    private(set) var controller: AVPlayerViewController?
    private let player: AVPlayer
    /// Called when the viewer closes the player (Back on the remote).
    var onClose: () -> Void = {}
    /// Unused on Apple TV (no Picture in Picture here); kept so the model is the same on both.
    var onPictureInPicture: (Bool) -> Void = { _ in }
    /// Dismissed by the app (an error to show, the film ended), not by the viewer.
    private var dismissing = false
    private var captionLabel: UILabel?

    init(player: AVPlayer) {
        self.player = player
    }

    func update(host: UIViewController, showsPlayer: Bool, tint: UIColor) {
        if showsPlayer {
            let controller = self.controller ?? makeController(tint: tint)
            if controller.presentingViewController == nil {
                // After this update: presenting during one is refused.
                Task { @MainActor [weak self] in
                    guard self != nil, controller.presentingViewController == nil, host.view.window != nil else { return }
                    host.present(controller, animated: true)
                }
            }
        } else if let controller, controller.presentingViewController != nil {
            dismissing = true
            controller.dismiss(animated: false) { [weak self] in self?.dismissing = false }
        }
    }

    func setContextualAction(_ action: PlayerModel.ContextualAction?, perform: @escaping (PlayerModel.ContextualAction) -> Void) {
        guard let controller else { return }
        guard let action else {
            controller.contextualActions = []
            return
        }
        controller.contextualActions = [UIAction(title: action.title) { _ in perform(action) }]
    }

    private var menus: [UIMenuElement] = []
    var onNext: () -> Void = {}
    var onReject: () -> Void = {}

    func playbackMenus(_ plan: PlaybackPlan, bitrate: Int, change: @escaping (PlanOptions) -> Void) {
        let version = plan.version
        let options = PlanOptions(audioIndex: plan.audioIndex, subtitleIndex: plan.subtitleIndex,
                                  versionID: version.id, maxBitrate: bitrate)
        menus = []
        if plan.versions.count > 1 {
            let versions = plan.versions.enumerated().map { index, other in
                UIAction(title: other.label(position: index), state: other.id == version.id ? .on : .off) { _ in
                    guard other.id != version.id else { return }
                    let language = version.subtitles.first { $0.index == plan.subtitleIndex }?.language
                    let subtitle = language.flatMap { code in
                        other.subtitles.first { $0.isText && $0.language == code }?.index
                    }
                    change(PlanOptions(subtitleIndex: subtitle, versionID: other.id, maxBitrate: bitrate))
                }
            }
            menus.append(UIMenu(title: "Version", children: versions))
        }
        let quality = PlaybackSettings.qualities.map { choice in
            UIAction(title: choice.title, state: bitrate == choice.bitrate ? .on : .off) { _ in
                guard bitrate != choice.bitrate else { return }
                var new = options
                new.maxBitrate = choice.bitrate
                change(new)
            }
        }
        menus.append(UIMenu(title: "Quality", children: quality))
        if version.audio.count > 1 {
            menus.append(UIMenu(title: "Audio Track", children: version.audio.map { track in
                UIAction(title: track.label, state: track.index == plan.audioIndex ? .on : .off) { _ in
                    var new = options
                    new.audioIndex = track.index
                    new.noDirectPlay = true
                    change(new)
                }
            }))
        }
        if !version.subtitles.isEmpty {
            let off = UIAction(title: "Off", state: plan.subtitleIndex == nil ? .on : .off) { _ in
                var new = options
                new.subtitleIndex = nil
                change(new)
            }
            let tracks = version.subtitles.map { track in
                UIAction(title: track.menuLabel, state: track.index == plan.subtitleIndex ? .on : .off) { _ in
                    var new = options
                    new.subtitleIndex = track.index
                    new.noDirectPlay = true
                    change(new)
                }
            }
            menus.append(UIMenu(title: "Subtitle Track", children: [off] + tracks))
        }
        controller?.transportBarCustomMenuItems = menus
    }

    func propose(_ next: VideoItem?, duration: Double?) {
        guard let next, let duration, duration > 15 else { return }
        let title = [next.episodeCode, next.name].compactMap { $0 }.joined(separator: " · ")
        let proposal = AVContentProposal(contentTimeForTransition: CMTime(seconds: duration - 10, preferredTimescale: 600),
                                         title: title, previewImage: nil)
        proposal.automaticAcceptanceInterval = 0
        player.currentItem?.nextContentProposal = proposal
    }

    func playerViewController(_ playerViewController: AVPlayerViewController, shouldPresent proposal: AVContentProposal) -> Bool {
        guard player.currentItem?.nextContentProposal === proposal else { return false }
        // Apple's player shows nothing without a proposal screen of ours.
        playerViewController.contentProposalViewController = NextEpisodeProposal()
        return true
    }

    func playerViewController(_ playerViewController: AVPlayerViewController, didAccept proposal: AVContentProposal) {
        if player.currentItem?.nextContentProposal === proposal { onNext() }
    }

    func playerViewController(_ playerViewController: AVPlayerViewController, didReject proposal: AVContentProposal) {
        if player.currentItem?.nextContentProposal === proposal { onReject() }
    }

    /// The film's chapters, as markers the remote can jump between.
    func setChapters(_ chapters: [Chapter], duration: Double?) {
        guard let item = player.currentItem, !chapters.isEmpty else { return }
        let groups = chapters.enumerated().map { index, chapter in
            let end = index + 1 < chapters.count ? chapters[index + 1].start : (duration ?? chapter.start + 1)
            let title = AVMutableMetadataItem()
            title.identifier = .commonIdentifierTitle
            title.value = chapter.name as NSString
            title.extendedLanguageTag = "und"
            let range = CMTimeRange(start: CMTime(seconds: chapter.start, preferredTimescale: 600), end: CMTime(seconds: max(end, chapter.start + 1), preferredTimescale: 600))
            return AVTimedMetadataGroup(items: [title], timeRange: range)
        }
        item.navigationMarkerGroups = [AVNavigationMarkersGroup(title: nil, timedNavigationMarkers: groups)]
    }

    /// A download's subtitle line. Apple TV doesn't download, so this only clears.
    func setCaption(_ text: String?) {
        guard let text else {
            captionLabel?.isHidden = true
            return
        }
        guard let overlay = controller?.contentOverlayView else { return }
        let label = captionLabel ?? makeCaptionLabel(in: overlay)
        if label.text != text { label.text = text }
        label.isHidden = false
    }

    private func makeCaptionLabel(in overlay: UIView) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.textAlignment = .center
        label.font = UIFont(name: BrandFont.regularName, size: Theme.TextStyle.largeTitle.size * 0.76)
        label.font = label.font.withSize(label.font.pointSize * CaptionSettings.scale)
        if CaptionSettings.background { label.backgroundColor = UIColor.black.withAlphaComponent(0.8) }
        label.textColor = UIColor(Theme.dark.palette.textPrimary)
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 0.9
        label.layer.shadowRadius = 3
        label.layer.shadowOffset = .zero
        label.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            label.widthAnchor.constraint(lessThanOrEqualTo: overlay.widthAnchor, multiplier: 0.8),
            label.bottomAnchor.constraint(equalTo: overlay.bottomAnchor, constant: -Theme.dark.tv.cardGap * 2),
        ])
        captionLabel = label
        return label
    }

    func reset() {
        if let controller, controller.presentingViewController != nil {
            dismissing = true
            controller.dismiss(animated: false) { [weak self] in self?.dismissing = false }
        }
        menus = []
        controller = nil
        captionLabel = nil
    }

    private func makeController(tint: UIColor) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.transportBarCustomMenuItems = menus
        controller.delegate = self
        controller.view.tintColor = tint
        controller.modalPresentationStyle = .fullScreen
        // Match the TV's frame rate and dynamic range to the film when the viewer allows it.
        controller.appliesPreferredDisplayCriteriaAutomatically = true
        self.controller = controller
        return controller
    }

    func playerViewControllerDidEndDismissalTransition(_ controller: AVPlayerViewController) {
        guard !dismissing else { return }
        onClose()
    }
}

/// Up Next, shown over the last seconds of an episode: the picture shrinks to the top and the
/// next episode's title sits under it with Play Next and Not Now. Plays on by itself at the end.
private final class NextEpisodeProposal: AVContentProposalViewController {
    override var preferredPlayerViewFrame: CGRect {
        guard let frame = playerViewController?.view.frame else { return .zero }
        let width = frame.width / 2
        return CGRect(x: (frame.width - width) / 2, y: frame.height * 0.08, width: width, height: width * 9 / 16)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let card = UIHostingController(rootView: NextEpisodeCard(
            title: contentProposal?.title ?? "",
            accept: { [weak self] in self?.dismissContentProposal(for: .accept, animated: true) },
            reject: { [weak self] in self?.dismissContentProposal(for: .reject, animated: true) }
        ).environment(\.theme, .dark))
        card.view.backgroundColor = .clear
        addChild(card)
        view.addSubview(card.view)
        card.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            card.view.topAnchor.constraint(equalTo: playerLayoutGuide.bottomAnchor),
            card.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            card.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            card.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        card.didMove(toParent: self)
    }
}

private struct NextEpisodeCard: View {
    @Environment(\.theme) private var theme
    let title: String
    let accept: () -> Void
    let reject: () -> Void

    var body: some View {
        VStack(spacing: theme.spacing.lg) {
            Text("Up Next").textStyle(.caption).foregroundStyle(theme.palette.textSecondary)
            Text(title).textStyle(.title).lineLimit(2).multilineTextAlignment(.center)
            HStack(spacing: theme.spacing.md) {
                Button("Play Next", action: accept).buttonStyle(.tvTinted)
                Button("Not Now", action: reject).buttonStyle(.tvTinted)
            }
        }
        .padding(.top, theme.spacing.screenInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

#endif
