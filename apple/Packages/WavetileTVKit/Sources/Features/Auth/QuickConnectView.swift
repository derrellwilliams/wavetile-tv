#if os(iOS)
import DesignSystem
import SwiftUI

struct QuickConnectView: View {
    @Environment(\.theme) private var theme
    @Bindable var model: SignInModel

    var body: some View {
        ScrollView {
            VStack(spacing: theme.grid.lines(1)) {
                VStack(spacing: theme.spacing.sm) {
                    Text("Quick Connect")
                        .textStyle(.title)
                    Text("On a device that's already signed in, open **Settings → Quick Connect** and enter this code.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(theme.palette.textSecondary)
                }

                codeView

                if let error = model.errorMessage {
                    VStack(spacing: theme.spacing.md) {
                        Label(error, glyph: .warning)
                            .foregroundStyle(theme.palette.textPrimary)
                        PrimaryButton("Try Again", cornerRadius: theme.radius.field) { model.startQuickConnect() }
                    }
                }

                Button("Sign in with password instead") {
                    model.path = [.password]
                }
                .buttonStyle(.text)
            }
            .padding(theme.spacing.screenInset)
            .formWidth()
        }
        .themedBackground()
        .navigationTitle(model.server?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.startQuickConnect() }
        .onDisappear { model.stopQuickConnect() }
    }

    @ViewBuilder private var codeView: some View {
        if let code = model.quickConnectCode {
            VStack(spacing: theme.spacing.md) {
                Text(code)
                    .textStyle(.code)
                    .kerning(6)
                    .contentTransition(.numericText())
                    .textSelection(.enabled)
                    .accessibilityLabel("Code \(code.map(String.init).joined(separator: " "))")
                HStack(spacing: theme.spacing.sm) {
                    ProgressView()
                    Text("Waiting for approval…")
                        .foregroundStyle(theme.palette.textSecondary)
                }
                .textStyle(.itemSubtitle)
                PrimaryButton("Copy Code", cornerRadius: theme.radius.field) {
                    UIPasteboard.general.string = code
                }
            }
            .padding(theme.spacing.lg)
            .frame(maxWidth: .infinity)
            .background(theme.palette.surface, in: .rect(cornerRadius: theme.radius.card))
        } else if model.errorMessage == nil {
            LoadingMark(size: 48).padding(theme.grid.sectionSpace) // grid-lint: allow (the code's height)
        }
    }
}
#endif
