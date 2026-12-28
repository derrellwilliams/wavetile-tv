#if os(tvOS)
import AVKit
import DesignSystem
import SwiftUI
import UIKit
import VideoLibrary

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
        controller = nil
        captionLabel = nil
    }

    private func makeController(tint: UIColor) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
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
#endif
