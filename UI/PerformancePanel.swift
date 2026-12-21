import SwiftUI

struct PerformancePanel: View {
    @ObservedObject var settings: EnhancementSettings
    @State private var expanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Quality Preset")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                    Picker("", selection: $settings.performancePreset) {
                        ForEach(PerformancePreset.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 130)
                }
                .onChange(of: settings.performancePreset) { _, preset in
                    settings.applyPerformancePreset(preset)
                }

                Toggle(isOn: $settings.preferNeuralEngine) {
                    Text("Prefer Neural Engine").font(.subheadline)
                }
                .toggleStyle(.switch)
                .tint(AppTheme.accent)

                Toggle(isOn: $settings.enableTileProcessing) {
                    Text("Tiled Processing (large images)").font(.subheadline)
                }
                .toggleStyle(.switch)
                .tint(AppTheme.accent)

                Text(settings.performancePreset.hint)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 10)
        } label: {
            Label("Performance (Air)", systemImage: "thermometer.medium")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)
        }
        .padding(14)
        .background(AppTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
