import DesignSystem
import JellyfinKit
import SwiftUI

/// Profile and settings, revealed under the main UI by `SideDrawer` (opened from the profile button on each tab).
struct SettingsDrawer: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Bindable var app: AppModel
    let session: ServerSession
    @State private var confirmSignOut = false
    @AppStorage(PlaybackSettings.qualityKey) private var maxBitrate = PlaybackSettings.original

    var body: some View {
        SettingsForm {
            Section {
                profileHeader
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Section("Account") {
                SettingsValue("Server", glyph: .server, value: session.serverName)
                SettingsValue("Address", glyph: .address, value: session.serverURL.host() ?? session.serverURL.absoluteString)
                SettingsValue(
                    "Connection",
                    glyph: session.serverURL.scheme == "https" ? .lock : .lockOpen,
                    value: session.serverURL.scheme == "https" ? "Encrypted" : "Unencrypted"
                )
            }

            Section("Appearance") {
                Picker(selection: $app.theme) {
                    ForEach(Theme.all) { theme in
                        Text(theme.name).tag(theme)
                    }
                } label: {
                    SettingsLabel("Theme", glyph: .appearance)
                }
                .pickerStyle(.menu)
            }

            Section("Playback") {
                Picker(selection: $maxBitrate) {
                    ForEach(PlaybackSettings.qualities, id: \.bitrate) { Text($0.title).tag($0.bitrate) }
                } label: {
                    SettingsLabel("Streaming Quality", glyph: .speed)
                }
                .pickerStyle(.menu)
            }

            Section("About") {
                SettingsValue("Version", glyph: .settings, value: Self.version)
            }

            Section {
                Button {
                    confirmSignOut = true
                } label: {
                    Label("Sign Out", glyph: .signOut)
                }
                .confirmationDialog("Sign out of \(session.serverName)?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                    Button("Sign Out", role: .destructive) { app.signOut() }
                }
            }
        }
    }

    /// "0.1 (202612271530)": the build number tells one TestFlight upload from the next.
    private static let version: String = {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }()

    private var profileHeader: some View {
        // Avatar (72) + one module + name and server (28 + 20): seven modules.
        VStack(alignment: .leading, spacing: theme.grid.module) {
            Avatar()
            VStack(alignment: .leading, spacing: 0) {
                Text(session.userName)
                    .textStyle(.title)
                Text(session.serverName)
                    .textStyle(.itemSubtitle)
                    .foregroundStyle(theme.palette.textSecondary)
            }
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        }
        .padding(.top, theme.grid.lines(1))
    }
}
