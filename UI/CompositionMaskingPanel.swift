import SwiftUI
import UniformTypeIdentifiers
import AppKit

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
                          defaultValue: 0.50, showReset: true)
                SliderRow(title: "Tone Preservation", value: $settings.tonePreservation,
                          defaultValue: 0.70, showReset: true)
                SliderRow(title: "Face / Skin Protection", value: $settings.faceSkinProtection,
                          defaultValue: 0.80, showReset: true)
                SliderRow(title: "Grain Preservation", value: $settings.grainPreservation,
                          defaultValue: 0.40, showReset: true)
                SliderRow(title: "Mask Feather", value: $settings.maskFeather,
                          range: 0...128, step: 1, unit: "px",
                          defaultValue: 32, showReset: true)

                HStack(spacing: 10) {
                    Button("Load Custom Mask…") { loadMask() }
                        .buttonStyle(NESecondaryButtonStyle())
                    Button("Clear Mask") { settings.customMaskURL = nil }
                        .buttonStyle(NESecondaryButtonStyle())
                        .disabled(settings.customMaskURL == nil)
                        .opacity(settings.customMaskURL == nil ? 0.45 : 1)
                }
                .padding(.top, 4)

                if settings.customMaskURL != nil {
                    Label("Custom mask loaded", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AppTheme.accent)
                }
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

    private func loadMask() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            if response == .OK { settings.customMaskURL = panel.url }
        }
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
