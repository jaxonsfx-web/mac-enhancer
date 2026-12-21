import SwiftUI

struct DLSSStylePanel: View {
    @ObservedObject var settings: EnhancementSettings
    @State private var expanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("NR Style")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                    Picker("", selection: $settings.nrStyle) {
                        ForEach(NRStyle.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 130)
                }

                HStack {
                    Text("Scale")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                    Picker("", selection: $settings.scale) {
                        ForEach(ScaleFactor.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 130)
                }

                SliderRow(title: "NR Intensity", value: $settings.nrIntensity)
                SliderRow(title: "NR Passes", value: $settings.nrPasses, range: 1...4, step: 1)
                SliderRow(title: "Local Tone Strength", value: $settings.localToneStrength)
                SliderRow(title: "Local Structure Strength", value: $settings.localStructureStrength)
                SliderRow(title: "Skin Structure Strength", value: $settings.skinStructureStrength)

                Toggle(isOn: $settings.automaticMask) {
                    Text("Automatic Mask").font(.subheadline)
                }
                .toggleStyle(.switch)
                .tint(AppTheme.accent)
            }
            .padding(.top, 10)
        } label: {
            Label("DLSS Neural Model", systemImage: "brain.head.profile")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)
        }
        .padding(14)
        .background(AppTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onChange(of: settings.nrStyle) { _, style in
            settings.applyStylePreset(style)
        }
    }
}
