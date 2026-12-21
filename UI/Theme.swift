import SwiftUI

enum AppTheme {
    // Charcoal stack matching reference
    static let background     = Color(red: 0.09, green: 0.09, blue: 0.10)
    static let panel          = Color(red: 0.14, green: 0.14, blue: 0.15)
    static let panelElevated  = Color(red: 0.17, green: 0.17, blue: 0.18)
    static let field          = Color(red: 0.11, green: 0.11, blue: 0.12)
    static let border         = Color.white.opacity(0.06)
    static let borderStrong   = Color.white.opacity(0.10)

    static let accent         = Color(red: 0.15, green: 0.72, blue: 0.88) // cyan-blue
    static let accentDim      = Color(red: 0.15, green: 0.72, blue: 0.88).opacity(0.35)
    static let accentSoft     = Color(red: 0.20, green: 0.55, blue: 0.70)

    static let textPrimary    = Color.white.opacity(0.92)
    static let textSecondary  = Color.white.opacity(0.48)
    static let textTertiary   = Color.white.opacity(0.32)

    static let segmentFill    = Color(red: 0.22, green: 0.22, blue: 0.24)
    static let segmentIdle    = Color.clear

    static let corner: CGFloat = 12
    static let cornerSmall: CGFloat = 8
    static let panelPadding: CGFloat = 16
}
