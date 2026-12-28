#if os(iOS)
import DesignSystem
import SwiftUI

/// A browse row: glyph and title (Library's sections).
struct LinkRow: View {
    @Environment(\.theme) private var theme
    let title: String
    let glyph: Glyph

    var body: some View {
        HStack(spacing: theme.grid.gutter) {
            // The glyph sits in a small cover's columns, so titles start where a track row's
            // title does after its thumbnail (the stack's gap is the gutter).
            glyph.image
                .foregroundStyle(theme.palette.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .gridSpan(theme.grid.smallCover)
            Text(title)
                .textStyle(.body)
                .foregroundStyle(theme.palette.textPrimary)
            Spacer()
        }
        // 20pt line + 2 × 12 = 44, the smallest tap target.
        .padding(.vertical, theme.spacing.md)
        .contentShape(.rect)
    }
}
#endif
