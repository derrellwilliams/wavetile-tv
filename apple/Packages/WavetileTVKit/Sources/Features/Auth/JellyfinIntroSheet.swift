#if os(iOS)
import DesignSystem
import SwiftUI

/// From sign-in, for someone who installed Wavetile TV without a Jellyfin server: what it is, what
/// they need, and where to get it.
struct JellyfinIntroSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    private static let jellyfinURL = URL(string: "https://jellyfin.org")!
    /// Jellyfin's own steps for installing a server and adding media.
    private static let guideURL = URL(string: "https://jellyfin.org/docs/general/quick-start/")!

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: theme.grid.lines(1)) {
                    section(
                        "What is Jellyfin?",
                        "Free software that streams your own movies and shows from a computer you control. Wavetile TV is a player for it, so it doesn't come with anything to watch."
                    )
                    section(
                        "What you need",
                        "A computer or home server running Jellyfin, with your movies and shows added. If someone shares their server with you, ask them for its address and an account."
                    )
                    VStack(spacing: theme.spacing.sm) {
                        link("Get Jellyfin", glyph: .server, url: Self.jellyfinURL)
                            .accessibilityHint("Opens jellyfin.org in your browser")
                        link("Server Setup Guide", glyph: .address, url: Self.guideURL)
                            .accessibilityHint("Opens Jellyfin's quick start guide in your browser")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(theme.spacing.screenInset)
            }
            .themedBackground()
            .navigationTitle("New to Jellyfin?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                TintedSheetButton("Close", glyph: .close, placement: .cancellationAction) { dismiss() }
            }
            .tintedSystemBack()
        }
        // A little over half, so the last button clears the sheet's curved corners.
        .presentationDetents([.fraction(0.58), .large])
        .presentationBackground(theme.palette.background)
    }

    private func section(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.sm) {
            Text(title)
                .textStyle(.title)
                .foregroundStyle(theme.palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .textStyle(.reading)
                .readingMeasure()
                .foregroundStyle(theme.palette.textSecondary)
        }
    }

    private func link(_ title: String, glyph: Glyph, url: URL) -> some View {
        Link(destination: url) {
            Label(title, glyph: glyph)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.tinted(cornerRadius: theme.radius.field))
    }
}

#if DEBUG
#Preview {
    JellyfinIntroSheet()
}
#endif
#endif
