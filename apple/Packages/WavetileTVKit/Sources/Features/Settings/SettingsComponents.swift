#if os(iOS)
import DesignSystem
import JellyfinKit
import Nuke
import NukeUI
import SwiftUI

/// A native grouped `Form` in the theme's colors, for the Settings drawer. Rows are system controls (`LabeledContent`, `Toggle`, menu `Picker`, `Button`)
/// with Phosphor icons; the form handles separators, highlights, headers and large text stacking.
struct SettingsForm<Content: View>: View {
    @Environment(\.theme) private var theme
    var selection: Binding<Set<String>>?
    @ViewBuilder let content: Content

    init(selection: Binding<Set<String>>? = nil, @ViewBuilder content: () -> Content) {
        self.selection = selection
        self.content = content()
    }

    var body: some View {
        if let selection {
            styled(List(selection: selection) { Group { content }.listRowBackground(theme.palette.surface).listRowSeparator(.hidden) }.listStyle(.insetGrouped))
        } else {
            styled(Form { Group { content }.listRowBackground(theme.palette.surface).listRowSeparator(.hidden) })
        }
    }

    private func styled(_ form: some View) -> some View {
        form
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .textStyle(.body)
            .labelStyle(.tintedIcon)
            .toggleStyle(.switch)
            .tint(theme.palette.toggle)
            .foregroundStyle(theme.palette.textPrimary)
            .themedBackground()
    }
}

/// The label of a row with a control or value beside it (toggle, menu, value). It sets the form's
/// label style itself: those rows lay out their label their own way at accessibility text sizes and
/// cut the title off.
struct SettingsLabel: View {
    private let title: String
    private let glyph: Glyph

    init(_ title: String, glyph: Glyph) {
        self.title = title
        self.glyph = glyph
    }

    var body: some View {
        Label(title, glyph: glyph).labelStyle(.tintedIcon)
    }
}

/// A read-only settings row: icon and title, with the value trailing (stacked at large sizes).
/// Read as one element, so VoiceOver says "Address, 192.168…" rather than a bare value.
struct SettingsValue: View {
    let title: String
    let glyph: Glyph
    let value: String

    init(_ title: String, glyph: Glyph, value: String) {
        self.title = title
        self.glyph = glyph
        self.value = value
    }

    var body: some View {
        LabeledContent {
            Text(value)
        } label: {
            SettingsLabel(title, glyph: glyph)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The account's profile picture as a circle `size` wide. Without a picture (or if it fails to load) it's the
/// Phosphor `user-circle` glyph in the accent color at `glyphSize`, the icon's size before pictures existed.
struct AvatarPicture: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var library: LibraryStore?
    var size: CGFloat = 72
    var glyphSize: CGFloat = 32

    var body: some View {
        if let url = library?.avatarURL {
            // The server sends the original; shrink it to the circle instead of decoding it whole.
            let request = ImageRequest(
                url: url,
                processors: [.resize(size: CGSize(width: size, height: size), unit: .points, contentMode: .aspectFill, crop: true)]
            )
            LazyImage(request: request) { state in
                if let image = state.image {
                    image.resizable().scaledToFill()
                } else if let cached = ImagePipeline.shared.cache[request] {
                    // Loaded before: shown from the first frame, so the glyph doesn't flash when
                    // a tab's bar builds its own copy.
                    Image(uiImage: cached.image).resizable().scaledToFill()
                } else {
                    // While loading or after a failure; the frame keeps the header from jumping.
                    glyph.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        } else {
            glyph
        }
    }

    private var glyph: some View {
        Glyph.user.image
            .resizable()
            .scaledToFit()
            .frame(width: glyphSize, height: glyphSize)
            .foregroundStyle(theme.palette.accent)
    }
}

/// The profile picture in iPhone Duo's side bar. The bar draws its icons in one flat color, which
/// turns a photo into a blank disc, and it goes by the `UIImage` rather than SwiftUI's rendering mode:
/// so this is a finished round picture, marked original.
struct SideBarAvatar: View {
    @Environment(\.theme) private var theme
    @Environment(\.displayScale) private var displayScale
    @Environment(LibraryStore.self) private var library: LibraryStore?

    var body: some View {
        let size = theme.artwork.barAvatar
        let request = ImageRequest(url: library?.avatarURL, processors: [
            .resize(size: CGSize(width: size, height: size), unit: .points, contentMode: .aspectFill, crop: true),
            .circle(),
        ])
        LazyImage(request: request) { state in
            if let image = state.imageContainer?.image ?? ImagePipeline.shared.cache[request]?.image {
                Image(uiImage: original(image))
            } else {
                Glyph.user.image
            }
        }
    }

    /// At the screen's scale: the bar sizes the icon from the image itself.
    private func original(_ image: UIImage) -> UIImage {
        guard let pixels = image.cgImage else { return image.withRenderingMode(.alwaysOriginal) }
        return UIImage(cgImage: pixels, scale: displayScale, orientation: image.imageOrientation).withRenderingMode(.alwaysOriginal)
    }
}

/// Profile avatar in the drawer's header.
struct Avatar: View {
    var body: some View {
        AvatarPicture()
            .accessibilityHidden(true)
    }
}
#endif
