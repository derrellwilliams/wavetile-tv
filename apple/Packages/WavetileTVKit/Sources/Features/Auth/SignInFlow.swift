#if os(iOS)
import DesignSystem
import SwiftUI

/// Server address → Quick Connect (preferred) or username/password.
struct SignInFlow: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var model: SignInModel
    @State private var showsJellyfinIntro = false
    /// Not set on appear: the keyboard waits for a tap, so the first screen shows whole.
    @FocusState private var addressFocused: Bool

    init(app: AppModel) {
        _model = State(initialValue: SignInModel(app: app))
    }

    var body: some View {
        NavigationStack(path: $model.path) {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        mark(statusBar: proxy.safeAreaInsets.top)
                        VStack(alignment: .leading, spacing: theme.grid.lines(2)) {
                            welcome
                            VStack(alignment: .leading, spacing: theme.grid.lines(1)) {
                                connectForm
                                introLink
                            }
                        }
                        .padding(.top, theme.grid.lines(1))
                        .padding(.horizontal, theme.spacing.screenInset)
                        .formWidth()
                        // Its full height first, so the space over the cube shrinks and the text never truncates.
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    // At least the screen: the cube's space takes what the form leaves, so it gives way to
                    // the keyboard; taller text scrolls.
                    .frame(minHeight: proxy.size.height + proxy.safeAreaInsets.top)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .ignoresSafeArea(edges: .top)
                // No bar to fade under.
                .scrollEdgeEffectHidden(true, for: .top)
            }
            .themedBackground()
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: SignInModel.Route.self) { route in
                switch route {
                case .quickConnect: QuickConnectView(model: model)
                case .password: PasswordSignInView(model: model)
                }
            }
            .sheet(isPresented: $showsJellyfinIntro) { JellyfinIntroSheet() }
        }
    }

    /// The turning cube, on the margin over the headline.
    private func mark(statusBar: CGFloat) -> some View {
        WavetileMark(isAnimating: true, size: theme.artwork.signInMark)
            .offset(x: -WavetileMark.margin(size: theme.artwork.signInMark))
            .frame(maxWidth: .infinity, minHeight: theme.artwork.signInMark, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.top, statusBar + theme.grid.lines(1))
            .padding(.horizontal, theme.spacing.screenInset)
            .formWidth()
    }

    /// What Wavetile TV is and what it needs, with the launch screen's wave under the headline.
    private var welcome: some View {
        VStack(alignment: .leading, spacing: theme.grid.lines(1)) {
            Text(model.isReauthenticating ? "Welcome back" : "Your movies and shows")
                .textStyle(.largeTitle)
                .tracking(theme.typography.displayTracking)
                // One line: a little smaller on narrower iPhones; wraps at accessibility sizes.
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.7)
                .foregroundStyle(theme.palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            WaveMark(isAnimating: true, width: Lockup.waveWidth, lineWidth: WavetileMark.strokeWidth)
            Text(model.isReauthenticating
                ? "Enter the address you use to reach your Jellyfin server."
                : "Wavetile TV plays your Jellyfin library. Enter your server address to start.")
                .textStyle(.reading)
                .readingMeasure()
                .foregroundStyle(theme.palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var connectForm: some View {
        VStack(alignment: .leading, spacing: theme.spacing.md) {
            TextField(
                "Your Server",
                text: $model.addressText,
                prompt: Text("tv.example.com or 192.168.1.5:8096").foregroundStyle(theme.palette.textSecondary)
            )
            .textContentType(.URL)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.go)
            .onSubmit { Task { await model.connect() } }
            .focused($addressFocused)
            .signInField(isFocused: addressFocused) { addressFocused = true }
            notice
            PrimaryButton("Continue", isWorking: model.isWorking, cornerRadius: theme.radius.field, isFilled: true) {
                Task { await model.connect() }
            }
            .disabled(model.addressText.isEmpty || model.isWorking)
        }
    }

    /// The connection error, or a warning about the typed address.
    @ViewBuilder private var notice: some View {
        if let error = model.errorMessage {
            Label(error, glyph: .warning)
                .textStyle(.itemSubtitle)
                .foregroundStyle(theme.palette.textPrimary)
        } else {
            switch model.transportWarning {
            case .insecureRemote:
                Label("HTTP over the internet would send your password and token unencrypted. Use HTTPS, or the .ts.net name on Tailscale.", glyph: .lockOpen)
                    .textStyle(.itemSubtitle)
                    .foregroundStyle(theme.palette.textPrimary)
            case .insecureLocal:
                Label("Unencrypted connection. OK on your home network or over Tailscale only.", glyph: .lockOpen)
                    .textStyle(.itemSubtitle)
                    .foregroundStyle(theme.palette.textSecondary)
            case nil:
                EmptyView()
            }
        }
    }

    @ViewBuilder private var introLink: some View {
        // Someone signing in again already has a server.
        if !model.isReauthenticating {
            Button { showsJellyfinIntro = true } label: {
                Text("New to Jellyfin?")
                    .textStyle(.itemSubtitle)
                    .foregroundStyle(theme.palette.accent)
                    .frame(minHeight: theme.grid.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Explains what Jellyfin is and how to get a server")
        }
    }
}

extension View {
    /// The sign-in screens' text fields: outlined, so they don't read as another filled button, and
    /// brighter while typing. Their buttons share the radius. The caller owns the field's focus
    /// (one `.focused` binding per field): pass whether it has it, and how to give it.
    func signInField(isFocused: Bool, focus: @escaping () -> Void) -> some View {
        modifier(SignInField(isFocused: isFocused, focus: focus))
    }
}

private struct SignInField: ViewModifier {
    @Environment(\.theme) private var theme
    let isFocused: Bool
    let focus: () -> Void

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.radius.field)
        content
            .textStyle(.body)
            .foregroundStyle(theme.palette.textPrimary)
            .padding(theme.spacing.md)
            .frame(minHeight: theme.grid.formControl)
            .background {
                // The padding is part of the field: a tap there starts typing too. Only the
                // background takes it, so taps on the text still move the cursor and select.
                shape.fill(theme.palette.surface)
                    .contentShape(shape)
                    .onTapGesture(perform: focus)
            }
            .overlay {
                shape.strokeBorder(isFocused ? theme.palette.accent : theme.palette.textSecondary, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .animation(theme.motion.snappy, value: isFocused)
    }
}

#if DEBUG
private extension SignInFlow {
    init(model: SignInModel) {
        _model = State(initialValue: model)
    }
}

#Preview {
    SignInFlow(app: .preview(signedIn: false)).measuresGridContentWidth().preferredColorScheme(.dark)
}

#Preview("Light") {
    SignInFlow(app: .preview(signedIn: false))
        .measuresGridContentWidth()
        .environment(\.theme, .light)
        .preferredColorScheme(.light)
}

#Preview("Above the keyboard") {
    VStack(spacing: 0) {
        SignInFlow(app: .preview(signedIn: false))
        Color.gray.frame(height: 300) // grid-lint: allow (a keyboard's height, less the bottom safe area)
    }
    .measuresGridContentWidth()
    .preferredColorScheme(.dark)
}

#Preview("Error") {
    let model = SignInModel(app: .preview(signedIn: false))
    model.addressText = "tv.example.com"
    model.errorMessage = "No Jellyfin server found at that address."
    return SignInFlow(model: model).measuresGridContentWidth().preferredColorScheme(.dark)
}
#endif
#endif
