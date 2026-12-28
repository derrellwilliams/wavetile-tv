#if os(iOS)
import DesignSystem
import JellyfinKit
import SwiftUI
import VideoDownloads

/// Profile and settings, revealed under the main UI by `SideDrawer` (opened from the profile button on each tab).
struct SettingsDrawer: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Bindable var app: AppModel
    let session: ServerSession
    @State private var confirmSignOut = false
    @AppStorage(PlaybackSettings.qualityKey) private var maxBitrate = PlaybackSettings.original
    @AppStorage(DownloadSettings.qualityKey) private var downloadQuality = DownloadQuality.standard.rawValue
    @AppStorage(DownloadSettings.cellularKey) private var downloadOnCellular = false
    @AppStorage(DownloadSettings.deleteWatchedKey) private var deleteWatched = false
    @State private var confirmRemoveAll = false
    let downloads: DownloadsStore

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

            LetterboxdSettings()
            CaptionPreferences()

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

            Section {
                Picker(selection: $downloadQuality) {
                    ForEach(DownloadQuality.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                } label: {
                    SettingsLabel("Quality", glyph: .download)
                }
                .pickerStyle(.menu)
                Toggle(isOn: $downloadOnCellular) { SettingsLabel("Use Cellular Data", glyph: .address) }
                Toggle(isOn: $deleteWatched) { SettingsLabel("Delete When Watched", glyph: .watched) }
                SettingsValue("On This iPhone", glyph: .downloads, value: storageText)
                Button(role: .destructive) {
                    confirmRemoveAll = true
                } label: {
                    Label("Remove All Downloads", glyph: .trash)
                }
                .disabled(downloads.records.isEmpty)
                .confirmationDialog("Remove all downloads?", isPresented: $confirmRemoveAll, titleVisibility: .visible) {
                    Button("Remove All", role: .destructive) { downloads.removeAll() }
                } message: {
                    Text("You can download them again anytime.")
                }
            } header: {
                Text("Downloads")
            } footer: {
                Text("Files this iPhone plays as they are download as the original. Others are converted by your server at this quality.")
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

    /// "6.1 GB in 2", or the space free while there are none.
    private var storageText: String {
        let used = downloads.usedBytes
        let count = downloads.records.filter(\.isFinished).count
        let free = downloads.freeBytes.map { "\(DownloadRules.sizeText($0)) free" } ?? "Nothing yet"
        return count == 0 ? free : "\(DownloadRules.sizeText(used)) in \(count)"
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
#endif
