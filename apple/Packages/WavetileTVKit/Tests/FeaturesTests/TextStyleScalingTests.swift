import DesignSystem
import SwiftUI
import Testing

/// `capAligned` and `capCentered` scale a style's cap height with `dynamicTypeStyle`, so it must
/// name the Dynamic Type style that style's font really scales with.
@MainActor
struct TextStyleScalingTests {
    @Test(arguments: Theme.TextStyle.allCases)
    func dynamicTypeStyleMatchesTheFont(style: Theme.TextStyle) {
        let family = switch style {
        case .itemMetadata, .code, .monoCaption, .monoBody: BrandFont.monoFamily
        case .playbackSpeed: "GeistMono-Bold"
        default: BrandFont.family
        }
        let expected = BrandFont.font(style.dynamicTypeStyle, size: style.size, family: family)
        #expect(Theme.dark.typography.font(style) == expected)
    }
}
