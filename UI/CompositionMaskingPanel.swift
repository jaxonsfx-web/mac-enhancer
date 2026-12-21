import SwiftUI

struct CompositionMaskingPanel: View {
    @ObservedObject var settings: EnhancementSettings
    @State private var expanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    settings.applyDetailOnlyPreset = true
                    settings.applyDetailOnly()
                } label: {
                    Text("Apply Detail-Only Preset")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AppTheme.field)
                        .clipShape(RoundedRectangle(cornerRadius: AppTheme.cornerSmall, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: AppTheme.cornerSmall, style: .continuous)
                                .stroke(AppTheme.borderStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                SliderRow(title: "NR Color Strength", value: $settings.nrColorStrength,
                          defaultValue: 0.12, showReset: true)

            }
            .padding(.top, 12)
        } label: {
            Text("Composition & Masking")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(AppTheme.panelPadding)
        .background(AppTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.corner, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 1)
        )
    }


}

struct NESecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(AppTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(AppTheme.field)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cornerSmall, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.cornerSmall, style: .continuous)
                    .stroke(AppTheme.borderStrong, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
