import SwiftUI

/// App iconography: Phosphor Bold (https://phosphoricons.com), bundled as 24pt template vectors
/// in `Resources/Icons.xcassets`.
///
/// Views use semantic names (`.library`), never asset names, so swapping an icon or the whole
/// set is a one-line change here. To add one: add a case with its Phosphor name
/// and run `node apple/scripts/icons.mjs`.
public enum Glyph: String, CaseIterable, Sendable {
    case home = "house"
    case library = "film-strip"
    case shows = "television-simple"
    case kids = "balloon"
    case downloads = "box-arrow-down"
    case search = "magnifying-glass"
    case warning
    case lockOpen = "lock-open"
    case lock
    case copy
    case check
    case play
    case pause
    case next = "skip-forward"
    case previous = "skip-back"
    case settings = "gear-six"
    case signOut = "sign-out"
    case appearance = "palette"
    case server = "hard-drives"
    case address = "globe"
    case close = "x"
    case sort = "sort-ascending"
    case dismiss = "caret-down"
    case back = "caret-left"
    case more = "dots-three"
    case downloaded = "check-circle"
    case offline = "cloud-slash"
    case trash
    case download = "download-simple"
    case favorite = "heart"
    case favoriteFilled = "heart-fill"
    case collection = "squares-four"
    case add = "plus"
    case edit = "pencil-simple"
    case user
    case skipBack = "arrow-counter-clockwise"
    case skipForward = "arrow-clockwise"
    case chapters = "list-bullets"
    case speed = "gauge"
    case share = "export"
    case history = "clock-counter-clockwise"
    case hideWatched = "eye-slash"
    case rating = "star"
    case watched = "eye"

    /// 24pt template image; tints with `foregroundStyle`. Add `.resizable()` for other sizes.
    /// Decorative: VoiceOver skips it (otherwise it reads asset names like "magnifying-glass").
    /// Meaning comes from the surrounding `Label`, button title, or an explicit accessibility label.
    public var image: Image {
        Image(decorative: rawValue, bundle: .module)
    }

    /// The glyph with an accessibility label, for icon-only controls.
    public func image(label: String) -> Image {
        Image(rawValue, bundle: .module, label: Text(label))
    }

    /// The glyph with its color baked in, for places that recolor template images on their own
    /// (the glass tab bar forces its item colors and ignores `.tint` and appearance proxies).
    /// Decorative like `image`; pair it with a title.
    public func image(color: Color) -> Image {
        guard let base = UIImage(named: rawValue, in: .module, with: nil) else { return image }
        return Image(uiImage: base.withTintColor(UIColor(color), renderingMode: .alwaysOriginal))
    }
}

public extension Label where Title == Text, Icon == Image {
    /// `Label("Library", glyph: .library)`: the Phosphor equivalent of `Label(_:systemImage:)`.
    init(_ title: String, glyph: Glyph) {
        // Labeled icon so `.labelStyle(.iconOnly)` buttons still have a VoiceOver name.
        self.init { Text(title) } icon: { glyph.image(label: title) }
    }
}

public extension Button where Label == SwiftUI.Label<Text, Image> {
    /// `Button("Settings", glyph: .settings) { ... }`: the Phosphor equivalent of `Button(_:systemImage:action:)`.
    init(_ title: String, glyph: Glyph, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label(title, glyph: glyph) }
    }
}

/// Tan title and icon, for text buttons like "Sign Out".
/// At accessibility text sizes a form's own label layout cuts the title off beside the icon, so
/// there the title sits beside the icon only if it fits on one line, and under it otherwise.
public struct TintedIconLabelStyle: LabelStyle {
    public func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration)
    }

    /// Environment reads live in a View (see `TintedButtonStyle`).
    private struct StyledBody: View {
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize
        let configuration: LabelStyleConfiguration

        private var title: some View { configuration.title.foregroundStyle(theme.palette.textPrimary) }
        private var icon: some View { configuration.icon.foregroundStyle(theme.palette.accent) }

        var body: some View {
            if dynamicTypeSize.isAccessibilitySize {
                // Unlike a `Label`, a stack would have VoiceOver read the icon's name and then the title.
                let icon = icon.accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: theme.spacing.md) {
                        icon
                        title.lineLimit(1)
                    }
                    VStack(alignment: .leading, spacing: theme.spacing.xs) {
                        icon
                        title
                    }
                }
            } else {
                SwiftUI.Label { title } icon: { icon }
            }
        }
    }
}

public extension LabelStyle where Self == TintedIconLabelStyle {
    static var tintedIcon: TintedIconLabelStyle { .init() }
}

/// Icon-only button at an arbitrary size (Phosphor assets are 24pt templates).
/// Keeps a 44pt minimum hit target and an accessibility label.
public struct GlyphButton: View {
    private let title: String
    private let glyph: Glyph
    private let size: CGFloat
    private let action: () -> Void

    public init(_ title: String, glyph: Glyph, size: CGFloat = 24, action: @escaping () -> Void) {
        self.title = title
        self.glyph = glyph
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            glyph.image
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                // A different glyph is a new icon, so changes (play ↔ pause) use the icon swap.
                .id(glyph)
                .transition(.iconSwap)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(title)
    }
}

/// Empty and error states: a 22pt title and a subtle line, flush left on the screen margin and
/// hung 64pt below whatever's above (two grid steps, so it reads as its own block, not a caption
/// to the header), with any actions below. No glyph, so they sit on the same grid as content.
public struct EmptyState<Actions: View>: View {
    @Environment(\.theme) private var theme
    private let title: String
    private let message: String?
    private let actions: Actions

    public init(_ title: String, message: String? = nil, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title
        self.message = message
        self.actions = actions()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xs) {
            Text(title)
                .textStyle(.title)
                .foregroundStyle(theme.palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let message {
                Text(message)
                    .textStyle(.body)
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: theme.spacing.sm) {
                actions
            }
            .padding(.top, theme.grid.lines(1))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, theme.spacing.screenInset)
        .padding(.top, theme.grid.lines(3))
    }
}

#Preview {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 20) {
            ForEach(Glyph.allCases, id: \.self) { glyph in
                VStack(spacing: 6) {
                    glyph.image
                    Text(String(describing: glyph)).font(.caption2)
                }
            }
        }
        .padding()
    }
}
