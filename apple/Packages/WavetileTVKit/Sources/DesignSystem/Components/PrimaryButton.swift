import SwiftUI

/// Content buttons in the Apple Music / Apple Podcasts style: a faint wash of the accent with an
/// accent label. Capsules hold the main actions (Play, Shuffle, Retry); pills are the small
/// inline version (an episode row's play button). Glass is left to what floats above content
/// (toolbars, tab bar, mini player).
public struct TintedButtonStyle: ButtonStyle {
    public enum Size: Sendable { case regular, small }

    let size: Size
    /// Off while a button shows its spinner: it's busy, not unavailable, so it stays solid.
    var dimsWhenDisabled = true
    /// Nil draws the capsule; a radius matches a button to the field it sits under (sign-in), in shape and height.
    var cornerRadius: CGFloat?
    /// Solid accent with a canvas-colored label, for the one action a screen is there for
    /// (sign-in). Falls back to the tint while it can't be used, so it lights up when it can.
    var isFilled = false

    public func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration, size: size, dimsWhenDisabled: dimsWhenDisabled, cornerRadius: cornerRadius, isFilled: isFilled)
    }

    /// The environment is read here, inside a View, not in the style itself: a style's own
    /// `@Environment` reads can happen outside a view ("Accessing Environment outside of a View").
    /// Not named `Body`: that collides with `ButtonStyle.Body` on the iOS 27 SDK.
    private struct StyledBody: View {
        @Environment(\.theme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let configuration: ButtonStyleConfiguration
        let size: Size
        let dimsWhenDisabled: Bool
        let cornerRadius: CGFloat?
        let isFilled: Bool

        private var isAvailable: Bool { isEnabled || !dimsWhenDisabled }

        private func fill(pressed: Bool) -> Color {
            if isFilled, isAvailable { return theme.palette.accent.opacity(pressed ? 0.8 : 1) }
            return pressed ? theme.palette.tintPressed : theme.palette.tint
        }

        private var shape: AnyShape {
            cornerRadius.map { AnyShape(.rect(cornerRadius: $0)) } ?? AnyShape(.capsule)
        }

        var body: some View {
            let pressed = configuration.isPressed
            sized(configuration.label)
                .foregroundStyle(isFilled && isAvailable ? theme.palette.background : theme.palette.accent)
                .background(fill(pressed: pressed), in: shape)
                // A pill is shorter than a finger; its tap area still reaches 44pt.
                .frame(minHeight: 44)
                .contentShape(.rect)
                .scaleEffect(pressed && !reduceMotion ? theme.motion.pressedScale : 1)
                .animation(pressed ? theme.motion.pressIn : theme.motion.snappy, value: pressed)
                .opacity(isAvailable ? 1 : 0.4)
                .animation(isFilled ? theme.motion.snappy : nil, value: isAvailable)
        }

        @ViewBuilder private func sized(_ label: ButtonStyleConfiguration.Label) -> some View {
            switch size {
            case .regular:
                label
                    .textStyle(.body)
                    // md, not lg: three capsules (Play, Shuffle, About) share a row.
                    .padding(.horizontal, theme.spacing.md)
                    .frame(minHeight: cornerRadius == nil ? 48 : theme.grid.formControl)
            case .small:
                label
                    .textStyle(.caption)
                    .padding(.horizontal, theme.spacing.md)
                    .frame(minHeight: 28)
            }
        }
    }
}

public extension ButtonStyle where Self == TintedButtonStyle {
    /// A tinted capsule (Play, Shuffle, Retry).
    static var tinted: TintedButtonStyle { .init(size: .regular) }
    /// A tinted rectangle with rounded corners instead of the capsule (the sign-in screens).
    static func tinted(cornerRadius: CGFloat) -> TintedButtonStyle { .init(size: .regular, cornerRadius: cornerRadius) }
    /// A small tinted pill for inline actions.
    static func tinted(_ size: TintedButtonStyle.Size) -> TintedButtonStyle { .init(size: size) }
}

/// Low-emphasis actions with no background (Read More, Sign Out): accent label, optional
/// leading glyph, dims while pressed.
public struct TextButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration)
    }

    /// Environment reads live in a View (see `TintedButtonStyle`).
    private struct StyledBody: View {
        @Environment(\.theme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .textStyle(.body)
                .foregroundStyle(theme.palette.accent)
                .frame(minHeight: 44)
                .contentShape(.rect)
                .opacity(configuration.isPressed ? 0.5 : isEnabled ? 1 : 0.4)
                .animation(theme.motion.snappy, value: configuration.isPressed)
        }
    }
}

public extension ButtonStyle where Self == TextButtonStyle {
    /// An accent text button (Read More, Sign Out).
    static var text: TextButtonStyle { .init() }
}

/// A full-width tinted capsule with an optional leading glyph: the main action on a screen.
/// Swaps the label for a spinner while `isWorking`. With `progress` (0...1) it's Apple Podcasts'
/// resume button: a short bar after the glyph, and the title (the time left) in the mono face.
/// `isFilled` makes it solid, for the sign-in screens.
public struct PrimaryButton: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let title: LocalizedStringKey
    private let glyph: Glyph?
    private let isWorking: Bool
    private let progress: Double?
    private let cornerRadius: CGFloat?
    private let isFilled: Bool
    private let action: () -> Void

    /// The progress bar's width; short, so it reads as a status and not a scrubber.
    private static let progressWidth: CGFloat = 40

    public init(_ title: LocalizedStringKey, glyph: Glyph? = nil, isWorking: Bool = false, progress: Double? = nil, cornerRadius: CGFloat? = nil, isFilled: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.glyph = glyph
        self.isWorking = isWorking
        self.progress = progress.map { $0.isFinite ? min(max($0, 0), 1) : 0 }
        self.cornerRadius = cornerRadius
        self.isFilled = isFilled
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                HStack(spacing: theme.spacing.sm) {
                    glyph?.image
                        .resizable()
                        .frame(width: 18, height: 18)
                    if let progress {
                        ProgressView(value: progress)
                            .progressViewStyle(.linear)
                            .tint(theme.palette.accent)
                            .frame(width: Self.progressWidth)
                            .accessibilityHidden(true)
                    }
                    Text(title)
                        // Always a style: without one the title takes its container's font (13pt in a form's footer).
                        .textStyle(progress == nil ? .body : .monoBody)
                        // Shrinks a little rather than truncating in a crowded row, and more at accessibility text sizes.
                        .lineLimit(1)
                        .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.6 : 0.8)
                }
                .opacity(isWorking ? 0 : 1)
                if isWorking {
                    ProgressView().tint(isFilled ? theme.palette.background : theme.palette.accent)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(TintedButtonStyle(size: .regular, dimsWhenDisabled: !isWorking, cornerRadius: cornerRadius, isFilled: isFilled))
    }
}
