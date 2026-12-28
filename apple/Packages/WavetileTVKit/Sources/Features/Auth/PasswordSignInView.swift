#if os(iOS)
import DesignSystem
import SwiftUI

struct PasswordSignInView: View {
    @Environment(\.theme) private var theme
    @Bindable var model: SignInModel
    @State private var username = ""
    @State private var password = ""
    @FocusState private var focus: Field?

    private enum Field { case username, password }

    var body: some View {
        ScrollView {
            VStack(spacing: theme.spacing.md) {
                TextField("Username", text: $username, prompt: prompt("Username"))
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                    .signInField(isFocused: focus == .username) { focus = .username }
                SecureField("Password", text: $password, prompt: prompt("Password"))
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit(submit)
                    .signInField(isFocused: focus == .password) { focus = .password }
                if let error = model.errorMessage {
                    Label(error, glyph: .warning)
                        .textStyle(.itemSubtitle)
                        .foregroundStyle(theme.palette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                PrimaryButton("Sign In", isWorking: model.isWorking, cornerRadius: theme.radius.field, isFilled: true, action: submit)
                    .disabled(username.isEmpty || model.isWorking)
            }
            .padding(theme.spacing.screenInset)
            .formWidth()
        }
        .themedBackground()
        .navigationTitle(model.server?.name ?? "Sign In")
        .onAppear { focus = .username }
    }

    private func prompt(_ text: LocalizedStringKey) -> Text {
        Text(text).foregroundStyle(theme.palette.textSecondary)
    }

    private func submit() {
        Task { await model.signIn(username: username, password: password) }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PasswordSignInView(model: SignInModel(app: .preview(signedIn: false)))
    }
    .preferredColorScheme(.dark)
}
#endif
#endif
