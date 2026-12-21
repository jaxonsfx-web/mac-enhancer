import SwiftUI

struct PerformancePanel: View {
    @ObservedObject var settings: EnhancementSettings
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Quality Preset")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.textSecondary)
                    HStack(spacing: 0) {
                        ForEach(PerformancePreset.allCases) { preset in
                            let selected = settings.performancePreset == preset
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    settings.performancePreset = preset
                                    settings.applyPerformancePreset(preset)
                                }
                            } label: {
                                Text(preset.rawValue)
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? AppTheme.textPrimary : AppTheme.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(selected ? AppTheme.segmentFill : Color.clear)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(AppTheme.field)
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.cornerSmall, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppTheme.cornerSmall, style: .continuous)
                            .stroke(AppTheme.borderStrong, lineWidth: 1)
                    )
                }

                Toggle(isOn: $settings.preferNeuralEngine) {
                    Text("Prefer Neural Engine")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .toggleStyle(.switch)
                .tint(AppTheme.accent)

                Toggle(isOn: $settings.enableTileProcessing) {
                    Text("Tiled Processing")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .toggleStyle(.switch)
                .tint(AppTheme.accent)

                Text(settings.performancePreset.hint)
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 12)
        } label: {
            Text("Performance (Air)")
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
