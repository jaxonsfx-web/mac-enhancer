import SwiftUI

enum AppTheme {
    static let background     = Color(red: 0.07, green: 0.07, blue: 0.09)
    static let panel          = Color(red: 0.12, green: 0.12, blue: 0.15)
    static let panelElevated  = Color(red: 0.16, green: 0.16, blue: 0.20)
    static let field          = Color(red: 0.09, green: 0.09, blue: 0.11)
    static let border         = Color.white.opacity(0.07)
    static let borderStrong   = Color.white.opacity(0.12)

    static let accent         = Color(red: 0.45, green: 0.82, blue: 0.95)
    static let accentPink     = Color(red: 0.95, green: 0.55, blue: 0.75)
    static let accentSoft     = Color(red: 0.55, green: 0.65, blue: 0.95)
    static let accentGlow     = Color(red: 0.45, green: 0.82, blue: 0.95).opacity(0.35)

    static let textPrimary    = Color.white.opacity(0.94)
    static let textSecondary  = Color.white.opacity(0.52)
    static let textTertiary   = Color.white.opacity(0.32)

    static let segmentFill    = Color(red: 0.22, green: 0.24, blue: 0.30)
    static let success        = Color(red: 0.45, green: 0.90, blue: 0.70)

    static let corner: CGFloat = 16
    static let cornerSmall: CGFloat = 10
    static let panelPadding: CGFloat = 18
}
