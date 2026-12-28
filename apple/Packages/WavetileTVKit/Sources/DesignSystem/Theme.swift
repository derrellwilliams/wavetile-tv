import SwiftUI

/// Every visual decision in the app flows from a `Theme`.
///
/// To rebrand: edit `Theme.dark` below, or add a new static theme and pick it in
/// Settings → Appearance. Views read tokens via `@Environment(\.theme)`; they never
/// hard-code colors, fonts, spacing, radii, or animations.
public struct Theme: Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var palette: Palette
    public var typography: Typography
    public var spacing: Spacing
    public var radius: Radius
    public var artwork: Artwork
    public var grid = Grid()
    /// Apple TV sizes: posters, shelves, the hero and focus (from the LG app's 1080p tokens).
    public var tv = TV()
    public var motion: Motion
    /// Forced appearance. `nil` follows the system light/dark setting.
    public var colorScheme: ColorScheme?
    /// How faint something is when it can't be used right now: offline, movies
    /// and shows that aren't downloaded. Faint enough to read as unavailable, still legible.
    public var unavailableOpacity = 0.35

    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    public struct Palette: Sendable, Equatable {
        /// Brand color: tint for controls, selection, progress.
        public var accent: Color
        /// The faint accent wash behind tinted buttons, and the deeper one while pressed.
        public var tint: Color { accent.opacity(0.12) }
        /// Switch "on" color. Neutral gray in both themes: a tan or near-black tint would hide
        /// the knob or read as off.
        public var toggle = Color(hex: 0x6E6E73)
        public var tintPressed: Color { accent.opacity(0.2) }
        /// Behind a control that's switched on inside a tinted capsule (shuffle, repeat, sleep timer,
        /// a speed other than 1×), so every icon keeps the accent and state reads from the backing.
        public var controlOn: Color { accent.opacity(0.24) }
        public var background: Color
        public var surface: Color
        /// The main tan (in Dark): titles and primary text. Text is only ever this or `textSecondary`,
        /// never white.
        public var textPrimary: Color
        /// The subtle tan: the main tan 60% of the way from the background, as a solid color so it
        /// reads the same over artwork and glass.
        public var textSecondary: Color
        /// A hairline between rows. Unused: lists have no rules, space and the grid separate rows
        /// (see the design-system rules); kept so rules can come back without a new token.
        public var separator: Color
        /// Behind artwork that hasn't loaded (widgets).
        public var artworkPlaceholder: Color
        /// The download mark's dark grey disc on artwork. The same in both themes: it sits on
        /// artwork, not on the canvas.
        public var downloadMark = Color(hex: 0x262626).opacity(0.9)
        /// The download mark's icon: the Dark theme's tan, in both themes.
        public var downloadMarkIcon = Color(hex: 0xECE4D2)
    }

    /// One weight (Inter Regular), seven sizes: 12 · 14 · 16 · 18 · 20 · 22 · 36. Hierarchy comes from size,
    /// color and the mono face. Playback speed uses bold to match its neighboring icons.
    /// Every token scales with Dynamic Type (HIG).
    public struct Typography: Sendable, Equatable {
        #if os(tvOS)
        /// Apple TV: the LG app's scale on the same 1920×1080 canvas, read from across the room.
        public static let scale = (caption: CGFloat(21), small: CGFloat(24), body: CGFloat(24), large: CGFloat(32), lead: CGFloat(32), title: CGFloat(32), display: CGFloat(63))
        #else
        public static let scale = (caption: CGFloat(12), small: CGFloat(14), body: CGFloat(16), large: CGFloat(18), lead: CGFloat(20), title: CGFloat(22), display: CGFloat(36))
        #endif

        /// 36: screen and detail-page titles.
        public var largeTitle: Font
        /// 22: titles inside a screen (Now Playing, sheets, empty states, episodes).
        public var title: Font
        /// 18: shelf and section titles.
        public var sectionHeader: Font
        /// 20: secondary names under a title (a detail page's artist or show, the Now Playing artist).
        public var lead: Font
        /// 16: reading text, rows and buttons.
        public var body: Font
        /// 14: names under artwork and in rows.
        public var itemTitle: Font
        /// 14: the name under an item (artist, author, server) and short notes.
        public var itemSubtitle: Font
        /// 14, mono: metadata under or beside an item (counts, durations, dates, status).
        public var itemMetadata: Font
        /// 12: labels and fine print.
        public var caption: Font
        /// 36, mono: Quick Connect codes.
        public var code: Font
        /// 16, Geist Mono Bold: playback speed, matching the weight of adjacent control icons.
        public var playbackSpeed: Font {
            BrandFont.font(.body, size: Self.scale.body, family: "GeistMono-Bold")
        }
        /// Letter-spacing for 36pt titles: big type reads loose, so it's tightened.
        public var displayTracking: CGFloat = -0.5

        /// Line heights in points (at the default text size), one per size step, each a multiple of
        /// the 4pt sub-unit (`Grid`). 14 and 16 sit on one 20pt module, 36 on two, so names, rows and
        /// titles stack on the same lines. `reading` is 16pt running text (descriptions, transcripts,
        /// notes) on 24: five lines span six modules; `readingLead` is 20pt reading text (the About
        /// sheet) on 28. Applied with `.textStyle(_:)`, and they scale
        /// with Dynamic Type.
        #if os(tvOS)
        public static let lineHeights = (caption: CGFloat(28), small: CGFloat(32), body: CGFloat(32), reading: CGFloat(36), readingLead: CGFloat(44), large: CGFloat(40), lead: CGFloat(40), title: CGFloat(40), display: CGFloat(76))
        #else
        public static let lineHeights = (caption: CGFloat(16), small: CGFloat(20), body: CGFloat(20), reading: CGFloat(24), readingLead: CGFloat(28), large: CGFloat(24), lead: CGFloat(24), title: CGFloat(28), display: CGFloat(40))
        #endif

        /// The font for a text style.
        public func font(_ style: TextStyle) -> Font {
            switch style {
            case .largeTitle: largeTitle
            case .title: title
            case .sectionHeader: sectionHeader
            case .lead: lead
            case .body, .reading: body
            case .readingLead: lead
            case .itemTitle: itemTitle
            case .itemSubtitle: itemSubtitle
            case .itemMetadata: itemMetadata
            case .caption: caption
            case .code: code
            case .monoCaption: mono(.caption)
            case .monoBody: mono(.body)
            case .playbackSpeed: playbackSpeed
            }
        }

        /// Metadata (years, counts, durations, times) in the mono face: `.caption` is 12, `.body` 16,
        /// anything else 14.
        public func mono(_ style: Font.TextStyle) -> Font {
            Self.mono(style)
        }

        static func mono(_ style: Font.TextStyle) -> Font {
            let size = switch style {
            case .caption, .caption2, .footnote: Self.scale.caption
            case .body, .callout, .headline: Self.scale.body
            default: Self.scale.small
            }
            return BrandFont.font(style, size: size, family: BrandFont.monoFamily)
        }
    }

    /// A text style: one of the fonts above with its line height on the grid. Views apply it with
    /// `.textStyle(_:)`, never a bare `.font(_:)`, so every line lands on the 4pt sub-unit.
    public enum TextStyle: Sendable, CaseIterable {
        case largeTitle, title, sectionHeader, lead, readingLead, body, reading, itemTitle, itemSubtitle, itemMetadata, caption, code
        case monoCaption, monoBody, playbackSpeed

        /// Point size at the default text size (`Typography.scale`).
        public var size: CGFloat {
            let scale = Typography.scale
            return switch self {
            case .largeTitle, .code: scale.display
            case .title: scale.title
            case .sectionHeader: scale.large
            case .lead, .readingLead: scale.lead
            case .body, .reading, .monoBody, .playbackSpeed: scale.body
            case .itemTitle, .itemSubtitle, .itemMetadata: scale.small
            case .caption, .monoCaption: scale.caption
            }
        }

        /// The Dynamic Type style this style's font scales with (the `relativeTo:` of its font above).
        public var dynamicTypeStyle: Font.TextStyle {
            switch self {
            case .largeTitle, .code: .largeTitle
            case .title: .title2
            case .sectionHeader, .lead, .readingLead: .title3
            case .body, .reading, .monoBody, .playbackSpeed: .body
            case .itemTitle, .itemSubtitle, .itemMetadata: .subheadline
            case .caption, .monoCaption: .caption
            }
        }

        /// Cap height at the default text size: Inter's caps are 1490/2048 of the em, Geist Mono's 710/1000.
        public var capHeight: CGFloat {
            switch self {
            case .itemMetadata, .code, .monoCaption, .monoBody, .playbackSpeed: size * 0.71
            default: size * 1490 / 2048
            }
        }

        /// Line height at the default text size (`Typography.lineHeights`).
        public var lineHeight: CGFloat {
            let lines = Typography.lineHeights
            return switch self {
            case .largeTitle, .code: lines.display
            case .title: lines.title
            case .sectionHeader: lines.large
            case .lead: lines.lead
            case .body, .monoBody, .playbackSpeed: lines.body
            case .reading: lines.reading
            case .readingLead: lines.readingLead
            case .itemTitle, .itemSubtitle, .itemMetadata: lines.small
            case .caption, .monoCaption: lines.caption
            }
        }
    }

    /// Space inside a component, in steps of the 4pt sub-unit (`Grid.subUnit`). Space between
    /// blocks, shelves and sections is whole modules instead: `grid.lines(_:)`.
    public struct Spacing: Sendable, Equatable {
        #if os(tvOS)
        // Apple TV: Wavetile's steps ×1.75, as on the LG app.
        public var xs: CGFloat = 8
        public var sm: CGFloat = 14
        public var md: CGFloat = 22
        public var lg: CGFloat = 32
        /// Inside the TV-safe area, which tvOS already keeps clear.
        public var screenInset: CGFloat = 64
        #else
        /// One sub-unit: icon to label, a badge's padding.
        public var xs: CGFloat = 4
        /// Two sub-units: artwork to its caption, between a row's controls.
        public var sm: CGFloat = 8
        /// Three sub-units, the same as the column gutter: thumbnail to text, title to its shelf.
        public var md: CGFloat = 12
        /// Four sub-units: padding inside cards and sheets.
        public var lg: CGFloat = 16
        /// Leading/trailing inset for scrolling content: one module, and the grid's side margins.
        public var screenInset: CGFloat = 20
        #endif
    }

    /// Apple TV layout, in points on its 1920×1080 canvas (the LG app's tokens). Shelves and the
    /// grid use these fixed sizes rather than the iPhone's columns: the screen never changes size.
    public struct TV: Sendable, Equatable {
        public var posterWidth: CGFloat = 259
        public var posterHeight: CGFloat = 388
        /// Stills (Up Next, episodes): four across.
        public var stillWidth: CGFloat = 404
        public var stillHeight: CGFloat = 227
        public var personWidth: CGFloat = 180
        /// Between cards, across and down, and from a shelf's title to its cards.
        public var cardGap: CGFloat = 32
        /// Between shelves.
        public var shelfGap: CGFloat = 60
        /// Posters across the library grid.
        public var gridColumns = 6
        /// The least height of the spotlight and a page's header.
        public var hero: CGFloat = 780
        /// Widest the hero's text runs.
        public var heroText: CGFloat = 900
        /// Longest comfortable line of reading text.
        public var measure: CGFloat = 1100
        /// A button's height, and its icon.
        public var control: CGFloat = 84
        public var icon: CGFloat = 36
        /// Text fields on the sign-in screen.
        public var fieldWidth: CGFloat = 880
        /// The Quick Connect code, read from the sofa.
        public var codeSize: CGFloat = 112
        public var codeTracking: CGFloat = 12
        /// Focus: a tan frame and a slight lift on artwork; buttons fill tan.
        public var focusRing: CGFloat = 4
        public var focusScale: CGFloat = 1.04
        public var pressScale: CGFloat = 0.97
        /// The bar along the bottom of a still, for how far through it is.
        public var progressBar: CGFloat = 6
        /// The cube on the splash and sign-in screens.
        public var mark: CGFloat = 96
        /// Corner radius of focused artwork's frame and of buttons (the LG app's small radius).
        public var radius: CGFloat = 10
        /// How long the spotlight shows each film before the next.
        public var spotlightSeconds: Double = 12
    }

    public struct Radius: Sendable, Equatable {
        /// Small surfaces.
        public var small: CGFloat = 4
        /// Artwork corner radius. 0 = square corners.
        public var artwork: CGFloat = 0
        public var card: CGFloat = 16
        /// Text fields on a surface (the Add by URL field).
        public var field: CGFloat = 8
        public var sheet: CGFloat = 28
    }

    /// Fixed-size artwork and marks. Cover sizes are column spans: `Grid`'s cover formats.
    public struct Artwork: Sendable, Equatable {
        /// The download mark's disc in a tile's top-right corner (what plays offline).
        public var downloadMark: CGFloat = 24
        /// The icon inside the download mark.
        public var downloadMarkIcon: CGFloat = 12
        /// The smaller download mark on a compact tile's artwork (Home's Recently Played).
        public var compactDownloadMark: CGFloat = 16
        /// The icon inside the compact download mark.
        public var compactDownloadMarkIcon: CGFloat = 8
        /// The download icon at the end of a track row, and the saved and download marks in episode rows.
        public var rowStatusIcon: CGFloat = 16
        /// The stroke of a download's progress ring.
        public var ringWidth: CGFloat = 2.5
        /// The play/pause glyph in a small tinted pill (episode rows).
        public var pillIcon: CGFloat = 12
        /// The progress bar beside it, for an episode in progress.
        public var pillProgress: CGFloat = 28
        /// An icon in a bar button.
        public var barIcon: CGFloat = 24
        /// The turning cube over the sign-in headline. Any larger and its edges stop visibly short
        /// of the frame (`WavetileMark` keeps its stroke at one weight).
        public var signInMark: CGFloat = 56
        /// Now Playing's favorite and save buttons, and the play/pause glyph in its circle.
        public var playerIcon: CGFloat = 28
        /// Now Playing's previous and next glyphs.
        public var transportIcon: CGFloat = 32
        /// Now Playing's play/pause circle and the skip buttons' tap areas: three modules.
        public var playButton: CGFloat = 60
        /// The podcast skip glyphs (the interval sits inside them).
        public var skipIcon: CGFloat = 40
        /// The scrubber's bar at rest, and while dragged.
        public var scrubberHeight: CGFloat = 4
        public var scrubberActiveHeight: CGFloat = 8
        /// The scrubber's touch track: with the 16pt time line under it, two modules.
        public var scrubberTrack: CGFloat = 24
        /// The account's profile picture on the Profile bar button, when it has one.
        public var barAvatar: CGFloat = 32
        /// The cube centered in Home's bar.
        public var barMark: CGFloat = 36
        /// The wave drawn in the gap a pull to refresh opens.
        public var refreshWave: CGFloat = 72
        /// Width over height: posters are 2:3, stills and backdrops 16:9.
        public var posterRatio: CGFloat = 2 / 3
        public var stillRatio: CGFloat = 16 / 9
        /// The bar along the bottom of a still, for how far through it is.
        public var progressBar: CGFloat = 4
        public var shadowRadius: CGFloat = 12
        public var shadowOpacity: Double = 0.18
    }
    /// The layout grid, after Müller-Brockmann's *Grid Systems in Graphic Design*.
    ///
    /// Vertically, everything sits on one 20pt module (a line of 14 or 16pt text) with a 4pt
    /// sub-unit: spacing inside a component is whole sub-units, spacing between blocks whole
    /// modules. Horizontally, the content width (screen − 2 × `screenInset`) is split into 14
    /// columns with one 12pt gutter. 14 is 7 halved: a 4-column cover leaves 3½ on screen, and a
    /// 7-column one makes a 2-up grid. A wider window gets more columns, 7 at a time, not wider
    /// ones: iPhone Duo's inner display has 21 in portrait (3-up) and 28 in landscape (4-up), so
    /// covers stay about the size they are on every iPhone. Covers come in four formats that each span whole columns;
    /// shelves and grids pick one, never an ad-hoc size. `.gridSpan(_:)` turns a span into a
    /// width; `-gridOverlay` (debug) draws the columns and module lines.
    public struct Grid: Sendable, Equatable {
        /// The vertical module: one line of body and item text. Space between blocks, shelves
        /// and sections is a whole number of modules (`lines(_:)`), never a half.
        public var module: CGFloat = 20
        /// The sub-unit for space inside a component (`Spacing`): a fifth of the module.
        public var subUnit: CGFloat = 4
        /// Columns across the content width of an iPhone in portrait, and the fewest there are
        /// (`columns(in:)`).
        public var baseColumns: CGFloat = 14
        /// Wider windows gain columns in this step: one more half cover per row.
        public var columnStep: CGFloat = 7
        /// A column and its gutter on the largest iPhone, which wider windows keep to.
        public var columnPitch: CGFloat = 29.4
        /// The one horizontal gap: between columns, tiles in a shelf and cells in a grid. A grid
        /// with captions adds the caption block to its row gap (the caption sits in the tile).
        public var gutter: CGFloat = 12
        /// Small cover, 2 columns (1 of 7): thumbnails in rows.
        public var smallCover: CGFloat = 2
        /// Medium cover, 4 columns (2 of 7): Home's Recently Played, 3½ on screen.
        public var mediumCover: CGFloat = 4
        /// Large cover, 6 columns (3 of 7): titled shelves, 2⅓ on screen.
        public var largeCover: CGFloat = 6
        /// Half cover, 7 columns: tiles in 2-up grids (movies, shows, collections).
        public var halfCover: CGFloat = 7
        /// Poster in a shelf, 4 columns: 3½ on screen.
        public var posterCover: CGFloat = 4
        /// Still in a shelf (Up Next, episodes), 9 columns: about 1½ on screen.
        public var stillCover: CGFloat = 9
        /// Spotlight art, 10 columns centered: the show and episode pages' art over its blur.
        public var spotlightCover: CGFloat = 10
        /// Modules above a screen's first block (the head).
        public var head: CGFloat = 1
        /// Modules between shelves and sections.
        public var section: CGFloat = 2
        /// Modules below a screen's last block (the tail): deeper than the head, as on a page.
        public var tail: CGFloat = 3
        /// The smallest tap target (HIG), 11 sub-units.
        public var minTapTarget: CGFloat = 44
        /// The sign-in screens' fields and buttons, 14 sub-units: taller than a row's controls.
        public var formControl: CGFloat = 56
        /// Longest line of running text, in characters (about 10 words). On iPhone in portrait the
        /// content width is shorter than this, so it binds only on wider windows.
        public var readingMeasure: CGFloat = 66
        /// Widest a form or sign-in column gets, 28 modules: past it, a row's title and its value
        /// are too far apart to read as one line. Binds only on wider windows.
        public var formWidth: CGFloat = 560

        /// `n` whole modules.
        public func lines(_ n: CGFloat) -> CGFloat { n * module }

        /// Columns across a content width: 14, and 7 more each time another half cover fits.
        public func columns(in contentWidth: CGFloat) -> CGFloat {
            max(baseColumns, columnStep * ((contentWidth + gutter) / columnPitch / columnStep).rounded())
        }

        /// Whether a content width has room for more than an iPhone's columns (iPhone Duo's inner
        /// display). Pages set art beside their title instead of above it.
        public func isWide(_ contentWidth: CGFloat) -> Bool { columns(in: contentWidth) > baseColumns }

        /// Whether a content width holds two iPhone pages side by side, 14 columns each: iPhone
        /// Duo's inner display in landscape, where the fold runs down the middle. Detail pages
        /// split at the fold there (`DetailSpread`). Needs iOS 27.1, whose arrangement views find it.
        public func isSpread(_ contentWidth: CGFloat) -> Bool {
            guard #available(iOS 27.1, tvOS 27.1, *) else { return false }
            return columns(in: contentWidth) >= 2 * baseColumns
        }

        /// Width of one column for a content width.
        public func columnWidth(in contentWidth: CGFloat) -> CGFloat {
            let columns = columns(in: contentWidth)
            return max(0, (contentWidth - (columns - 1) * gutter) / columns)
        }

        /// Width of `span` columns and the gutters between them.
        public func span(_ span: CGFloat, in contentWidth: CGFloat) -> CGFloat {
            span * columnWidth(in: contentWidth) + max(0, span - 1) * gutter
        }
    }
}

// MARK: - Built-in themes

public extension Theme {
    /// Default brand: #1A1A1A canvas, light tan (#ECE4D2) type, logo, icons and controls,
    /// Inter throughout; Geist Mono for codes.
    /// The same values as the music app and `src/design/tokens.css`.
    static let dark = Theme(
        id: "dark",
        name: "Dark",
        palette: .init(
            accent: Color(hex: 0xECE4D2),
            background: Color(hex: 0x1A1A1A),
            surface: Color(hex: 0x262626),
            textPrimary: Color(hex: 0xECE4D2),
            textSecondary: Color(hex: 0x989388),
            separator: Color(hex: 0xECE4D2).opacity(0.12),
            artworkPlaceholder: Color(hex: 0x2E2E2E)
        ),
        typography: .init(
            largeTitle: BrandFont.font(.largeTitle, size: Typography.scale.display),
            title: BrandFont.font(.title2, size: Typography.scale.title),
            sectionHeader: BrandFont.font(.title3, size: Typography.scale.large),
            lead: BrandFont.font(.title3, size: Typography.scale.lead),
            body: BrandFont.font(.body, size: Typography.scale.body),
            itemTitle: BrandFont.font(.subheadline, size: Typography.scale.small),
            itemSubtitle: BrandFont.font(.subheadline, size: Typography.scale.small),
            itemMetadata: Typography.mono(.subheadline),
            caption: BrandFont.font(.caption, size: Typography.scale.caption),
            code: BrandFont.font(.largeTitle, size: Typography.scale.display, family: BrandFont.monoFamily)
        ),
        spacing: .init(),
        radius: .init(),
        artwork: .init(),
        motion: .standard,
        colorScheme: .dark
    )

    /// Light: the Dark theme inverted. Tan (#ECE4D2) canvas with #1A1A1A type, logo, icons and
    /// controls; same fonts, spacing and motion.
    static let light: Theme = {
        var theme = Theme.dark
        theme.id = "light"
        theme.name = "Light"
        theme.palette.accent = Color(hex: 0x1A1A1A)
        theme.palette.background = Color(hex: 0xECE4D2)
        theme.palette.surface = Color(hex: 0xE0D7C3)
        theme.palette.textPrimary = Color(hex: 0x1A1A1A)
        theme.palette.textSecondary = Color(hex: 0x75726B)
        theme.palette.separator = .black.opacity(0.12)
        theme.palette.artworkPlaceholder = Color(hex: 0xD9CFB9)
        theme.colorScheme = .light
        return theme
    }()

    static let all: [Theme] = [.dark, .light]
}

public extension EnvironmentValues {
    @Entry var theme: Theme = .dark
}

/// A text color dimmed when the view is disabled, for a default foreground style that keeps the
/// system's disabled look (a plain color would draw disabled rows at full strength).
public nonisolated struct EnabledAwareColor: ShapeStyle {
    let color: Color

    public init(_ color: Color) {
        self.color = color
    }

    public func resolve(in environment: EnvironmentValues) -> Color {
        environment.isEnabled ? color : color.opacity(0.4)
    }
}

public extension Color {
    /// `Color(hex: 0x151515)`: sRGB from a 24-bit hex literal, matching design-tool values.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

public extension View {
    /// Fills the screen with the theme background behind scrolling content, lists and forms.
    func themedBackground() -> some View {
        modifier(ThemedBackground())
    }
}

private struct ThemedBackground: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .scrollContentBackground(.hidden)
            #endif
            .background(theme.palette.background.ignoresSafeArea())
    }
}
