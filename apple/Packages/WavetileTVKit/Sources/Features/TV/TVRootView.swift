#if os(tvOS)
import DesignSystem
import SwiftUI

/// Apple TV's entry view: the splash, then sign-in or the sidebar. Dark only.
public struct TVRootView: View {
    var app: AppModel
    @State private var showsSplash = true
    @State private var showsReauthentication = false

    public init(app: AppModel) {
        self.app = app
    }

    public var body: some View {
        content
            .overlay {
                if showsSplash {
                    SplashScreen().transition(.opacity)
                }
            }
            .sheet(isPresented: $showsReauthentication) {
                TVSignInView(app: app)
            }
            .onChange(of: app.needsReauthentication) { _, needed in showsReauthentication = needed }
            .animation(Theme.dark.motion.smooth, value: phaseKey)
            .environment(\.theme, .dark)
            .font(Theme.dark.typography.body)
            .foregroundStyle(EnabledAwareColor(Theme.dark.palette.textPrimary))
            .tint(Theme.dark.palette.accent)
            .preferredColorScheme(.dark)
            .background(Theme.dark.palette.background.ignoresSafeArea())
            .onAppear { app.restore() }
            .task {
                try? await Task.sleep(for: .seconds(1))
                withAnimation(Theme.dark.motion.smooth) { showsSplash = false }
            }
    }

    @ViewBuilder private var content: some View {
        switch app.phase {
        case .launching:
            Color.clear
        case .signedOut:
            TVSignInView(app: app).transition(.opacity)
        case let .signedIn(signedIn):
            TVMainView(app: app, signedIn: signedIn)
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

/// Sign-in on Apple TV: the server address, then a Quick Connect code to approve from a phone
/// (typing a password with the remote is slow), with a password as the fallback.
struct TVSignInView: View {
    @Environment(\.theme) private var theme
    @State private var model: SignInModel
    @State private var username = ""
    @State private var password = ""
    @FocusState private var focus: Field?

    enum Field { case address, username, password }

    init(app: AppModel) {
        _model = State(initialValue: SignInModel(app: app))
    }

    var body: some View {
        VStack(spacing: theme.tv.cardGap) {
            WavetileMark(isAnimating: model.isWorking, size: theme.tv.mark, color: theme.palette.accent)
            switch model.path.last {
            case nil: addressStep
            case .quickConnect: quickConnectStep
            case .password: passwordStep
            }
            if let message = model.errorMessage {
                Text(message)
                    .textStyle(.body)
                    .foregroundStyle(theme.palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: theme.tv.fieldWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.palette.background.ignoresSafeArea())
        .onExitCommand {
            if !model.path.isEmpty {
                model.stopQuickConnect()
                model.path.removeAll()
            }
        }
    }

    private var addressStep: some View {
        VStack(spacing: theme.tv.cardGap) {
            Text("Sign In to Jellyfin").textStyle(.largeTitle)
            Text("Enter your server’s address, like 192.168.1.20:8096.")
                .textStyle(.body)
                .foregroundStyle(theme.palette.textSecondary)
            TextField("Server Address", text: $model.addressText)
                .keyboardType(.URL)
                .textContentType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($focus, equals: .address)
                .onSubmit { Task { await model.connect() } }
            if model.transportWarning == .insecureRemote {
                Text("Plain HTTP over the internet isn’t allowed. Use HTTPS, or the server’s .ts.net name on Tailscale.")
                    .textStyle(.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            }
            Button(model.isWorking ? "Connecting…" : "Continue") { Task { await model.connect() } }
                .buttonStyle(.tvTinted)
                .disabled(model.isWorking)
        }
    }

    private var quickConnectStep: some View {
        VStack(spacing: theme.tv.cardGap) {
            Text("Approve This Apple TV").textStyle(.largeTitle)
            Text("On your phone, open Jellyfin, go to Quick Connect and enter this code.")
                .textStyle(.body)
                .foregroundStyle(theme.palette.textSecondary)
                .multilineTextAlignment(.center)
            Text(model.quickConnectCode ?? "······")
                .font(BrandFont.font(fixedSize: theme.tv.codeSize, family: BrandFont.monoFamily))
                .tracking(theme.tv.codeTracking)
                .monospacedDigit()
                .accessibilityLabel(model.quickConnectCode.map { "Code \($0.map(String.init).joined(separator: " "))" } ?? "Getting a code")
            HStack(spacing: theme.spacing.lg) {
                Button("Use a Password Instead") {
                    model.stopQuickConnect()
                    model.path = [.password]
                }
                .buttonStyle(.tvTinted)
                Button("Back") {
                    model.stopQuickConnect()
                    model.path.removeAll()
                }
                .buttonStyle(.tvTinted)
            }
        }
        .onAppear { model.startQuickConnect() }
        .onDisappear { model.stopQuickConnect() }
    }

    private var passwordStep: some View {
        VStack(spacing: theme.tv.cardGap) {
            Text("Sign In").textStyle(.largeTitle)
            TextField("Username", text: $username)
                .textContentType(.username)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($focus, equals: .username)
            SecureField("Password", text: $password)
                .textContentType(.password)
                .focused($focus, equals: .password)
                .onSubmit(signIn)
            HStack(spacing: theme.spacing.lg) {
                Button(model.isWorking ? "Signing In…" : "Sign In", action: signIn)
                    .buttonStyle(.tvTinted)
                    .disabled(model.isWorking || username.isEmpty)
                Button("Back") { model.path.removeAll() }
                    .buttonStyle(.tvTinted)
            }
        }
    }

    private func signIn() {
        Task { await model.signIn(username: username, password: password) }
    }
}
#endif
