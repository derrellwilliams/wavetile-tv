import AVKit
import DesignSystem
import SwiftUI
import UIKit

/// The full-screen player's backdrop: black, with Wavetile's loading mark or an error in its type.
/// Apple's player is presented over it once there's something to play.
struct PlayerScreen: View {
    @Environment(\.theme) private var theme
    let model: PlayerModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            SystemPlayerHost(presentation: model.presentation, showsPlayer: model.plan != nil && model.errorMessage == nil, tint: UIColor(theme.palette.accent))
                .frame(width: 0, height: 0)
            if model.isLoading { LoadingMark() }
            if let message = model.errorMessage {
                VStack(spacing: theme.spacing.lg) {
                    EmptyState("Can’t Play This", message: message)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Close") { model.close() }
                        .buttonStyle(.tinted)
                }
                .padding(theme.spacing.screenInset)
                .frame(maxWidth: theme.grid.formWidth)
            }
        }
        .overlay(alignment: .topLeading) {
            if model.plan == nil || model.errorMessage != nil {
                GlyphButton("Close", glyph: .close) { model.close() }
                    .padding(theme.spacing.screenInset)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { OrientationLock.enterPlayer() }
        .onDisappear { OrientationLock.leavePlayer() }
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

/// Apple's player and its delegate, owned by the model so Picture in Picture outlives the
/// backdrop: the app is usable underneath while it plays, and Restore brings it back.
final class PlayerPresentation: NSObject, AVPlayerViewControllerDelegate {
    private(set) var controller: AVPlayerViewController?
    private weak var host: UIViewController?
    private let player: AVPlayer
    /// Called when the viewer closes the player (Done, swipe down, or closing Picture in Picture).
    var onClose: () -> Void = {}
    /// Picture in Picture started or stopped.
    var onPictureInPicture: (Bool) -> Void = { _ in }
    private var isInPictureInPicture = false
    private var pendingRestore: ((Bool) -> Void)?
    /// Dismissed by the app (an error to show), not by the viewer.
    private var dismissing = false

    init(player: AVPlayer) {
        self.player = player
    }

    func update(host: UIViewController, showsPlayer: Bool, tint: UIColor) {
        self.host = host
        if showsPlayer {
            let controller = self.controller ?? makeController(tint: tint)
            if controller.presentingViewController == nil, !isInPictureInPicture {
                // After this update: presenting during one is refused.
                Task { @MainActor in
                    guard controller.presentingViewController == nil, host.view.window != nil else { return }
                    host.present(controller, animated: pendingRestore != nil) { [weak self] in
                        self?.pendingRestore?(true)
                        self?.pendingRestore = nil
                    }
                }
            }
        } else if let controller, controller.presentingViewController != nil {
            dismissing = true
            controller.dismiss(animated: false) { [weak self] in self?.dismissing = false }
        }
    }

    /// Skip Intro, Skip Credits or Next Episode, over the player's bottom right. tvOS has
    /// `contextualActions` for this; iOS doesn't, so it's a button laid over Apple's controls.
    func setContextualAction(_ action: PlayerModel.ContextualAction?, perform: @escaping (PlayerModel.ContextualAction) -> Void) {
        skipButton?.removeFromSuperview()
        skipButton = nil
        guard let action, let view = controller?.view else { return }
        var configuration = UIButton.Configuration.filled()
        configuration.title = action.title
        configuration.baseBackgroundColor = tint
        configuration.baseForegroundColor = .black
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in perform(action) })
        button.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(button)
        NSLayoutConstraint.activate([
            button.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            // Clear of the scrubber and its buttons.
            button.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -96),
        ])
        skipButton = button
    }

    private var skipButton: UIButton?
    private var tint: UIColor = .white

    /// Done with the film: Picture in Picture ends too.
    func reset() {
        if let controller, controller.presentingViewController != nil {
            dismissing = true
            controller.dismiss(animated: false) { [weak self] in self?.dismissing = false }
        }
        controller = nil
        isInPictureInPicture = false
        pendingRestore = nil
    }

    private func makeController(tint: UIColor) -> AVPlayerViewController {
        self.tint = tint
        let controller = AVPlayerViewController()
        controller.player = player
        controller.delegate = self
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.updatesNowPlayingInfoCenter = true
        controller.view.tintColor = tint
        controller.modalPresentationStyle = .fullScreen
        self.controller = controller
        return controller
    }

    func playerViewController(_ controller: AVPlayerViewController, willEndFullScreenPresentationWithAnimationCoordinator coordinator: any UIViewControllerTransitionCoordinator) {
        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            guard let self, !context.isCancelled, !self.isInPictureInPicture, !self.dismissing else { return }
            self.onClose()
        }
    }

    func playerViewControllerWillStartPictureInPicture(_ controller: AVPlayerViewController) {
        isInPictureInPicture = true
        onPictureInPicture(true)
    }

    func playerViewControllerDidStopPictureInPicture(_ controller: AVPlayerViewController) {
        isInPictureInPicture = false
        // Closed from Picture in Picture rather than brought back.
        if controller.presentingViewController == nil, pendingRestore == nil { onClose() }
    }

    func playerViewController(_ controller: AVPlayerViewController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion: @escaping (Bool) -> Void) {
        guard controller.presentingViewController == nil else { return completion(true) }
        // The backdrop comes back (`onPictureInPicture(false)`) and presents the player again.
        pendingRestore = completion
        isInPictureInPicture = false
        onPictureInPicture(false)
    }
}

/// The app is portrait; only the player turns.
public enum OrientationLock {
    nonisolated(unsafe) static var mask: UIInterfaceOrientationMask = .portrait

    static func enterPlayer() {
        mask = .allButUpsideDown
        request(.landscape)
    }

    static func leavePlayer() {
        mask = .portrait
        request(.portrait)
    }

    private static func request(_ orientations: UIInterfaceOrientationMask) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientations)) { _ in }
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}

/// Tells the system which way the app may turn (`OrientationLock`).
public final class AppDelegate: NSObject, UIApplicationDelegate {
    public func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}
