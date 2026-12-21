import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct CompositionMaskingPanel: View {
    @ObservedObject var settings: EnhancementSettings
    @State private var expanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: $settings.applyDetailOnlyPreset) {
                    Text("Apply Detail-Only Preset").font(.subheadline)
                }
                .toggleStyle(.switch)
                .tint(AppTheme.accent)
                .onChange(of: settings.applyDetailOnlyPreset) { _, on in
                    if on { settings.applyDetailOnly() }
                }

                SliderRow(title: "NR Color Strength", value: $settings.nrColorStrength)
                SliderRow(title: "Tone Preservation", value: $settings.tonePreservation)
                SliderRow(title: "Face / Skin Protection", value: $settings.faceSkinProtection)
                SliderRow(title: "Grain Preservation", value: $settings.grainPreservation)
                SliderRow(title: "Mask Feather", value: $settings.maskFeather)

                HStack(spacing: 10) {
                    Button("Load Custom Mask…") { loadMask() }
                        .buttonStyle(.bordered)
                    Button("Clear Mask") { settings.customMaskURL = nil }
                        .buttonStyle(.bordered)
                        .disabled(settings.customMaskURL == nil)
                }

                if settings.customMaskURL != nil {
                    Text("Custom mask loaded")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.accent)
                }
            }
            .padding(.top, 10)
        } label: {
            Label("Composition & Masking", systemImage: "rectangle.dashed.badge.record")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)
        }
        .padding(14)
        .background(AppTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func loadMask() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            if response == .OK { settings.customMaskURL = panel.url }
        }
    }
}
