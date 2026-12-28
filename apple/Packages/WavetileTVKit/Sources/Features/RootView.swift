#if os(iOS)
import DesignSystem
import SwiftUI
import UIKit

/// App entry view: applies the theme and switches between sign-in and the main UI.
public struct RootView: View {
    var app: AppModel
    /// Covers the first moments after launch with the turning cube over the wave,
    /// picking up from the launch image.
    @State private var showsSplash = true
    /// False from the moment the splash starts to fade: touches and VoiceOver go to the app, not
    /// to the splash still fading out over it.
    @State private var splashCovers = true
    /// This window's sign-in-again sheet; another window keeps showing only the notice.
    @State private var showsReauthentication = false
    #if DEBUG
    /// The stand-in app behind `-showSignIn`, made once (a `@State` default is rebuilt on every
    /// init). Signing in on it goes back to the real app.
    private static let signInStandIn = DebugFlags.showSignIn ? AppModel.preview(signedIn: false) : nil
    @State private var showsSignInStandIn = DebugFlags.showSignIn
    #endif

    public init(app: AppModel) {
        self.app = app
    }

    public var body: some View {
        Group {
            #if DEBUG
            if showsSignInStandIn, let standIn = Self.signInStandIn {
                SignInFlow(app: standIn)
                    .onAppear { standIn.finishSignInAsStandIn = { showsSignInStandIn = false } }
            } else {
                content
            }
            #else
            content
            #endif
        }
        .safeAreaInset(edge: .top) {
            if app.needsReauthentication {
                Button("Session expired. Sign in again") { showsReauthentication = true }
                    .padding(app.theme.spacing.sm)
                    .frame(maxWidth: .infinity)
                    .background(app.theme.palette.surface)
            }
        }
        .sheet(isPresented: $showsReauthentication) {
            SignInFlow(app: app)
        }
        // Signed in again (here or in another window), or signed out.
        .onChange(of: app.needsReauthentication) { _, needed in
            if !needed { showsReauthentication = false }
        }
        .overlay {
            if showsSplash {
                // Starts as the static launch screen (the cube over "Wavetile"), so launch hands off without a jump.
                SplashScreen()
                    .allowsHitTesting(splashCovers)
                    .accessibilityHidden(!splashCovers)
                    .transition(.opacity)
            }
        }
        .animation(app.theme.motion.smooth, value: phaseKey)
        .environment(\.theme, app.theme)
        // Inter at body size, on the grid's 20pt line, for anything without a text style of its own
        // (form rows and headers, toggles, pickers, text fields), so nothing falls back to the system face.
        .font(app.theme.typography.body)
        .lineHeight(.multiple(factor: Theme.TextStyle.body.lineHeight / Theme.TextStyle.body.size))
        // The grid's content width, for `.gridSpan(_:)`.
        .measuresGridContentWidth()
        // The main tan for anything without a color of its own (form rows, values), never white;
        // dimmed when disabled, as the system style would be.
        .foregroundStyle(EnabledAwareColor(app.theme.palette.textPrimary))
        .tint(app.theme.palette.accent)
        .preferredColorScheme(app.theme.colorScheme)
        .background(app.theme.palette.background.ignoresSafeArea())
        .onAppear { app.restore() }
        .task {
            // Hold the splash for one second, then reveal the app.
            try? await Task.sleep(for: .seconds(1))
            // Hand the screen over first; the removed splash keeps the state it fades out with.
            splashCovers = false
            await Task.yield()
            withAnimation(app.theme.motion.smooth) { showsSplash = false }
        }
    }

    @ViewBuilder private var content: some View {
        switch app.phase {
        case .launching:
            Color.clear
        case .signedOut:
            SignInFlow(app: app)
                .transition(.opacity)
        case let .signedIn(signedIn):
            MainTabView(app: app, signedIn: signedIn)
                .id(signedIn.session)
                .transition(.opacity)
        }
    }

    private var phaseKey: Int {
        switch app.phase {
        case .launching: 0
        case .signedOut: 1
        case .signedIn: 2
        }
    }
}

#if DEBUG
#Preview("Signed in") {
    RootView(app: .preview())
}

#Preview("Signed out") {
    RootView(app: .preview(signedIn: false))
}
#endif
#endif
