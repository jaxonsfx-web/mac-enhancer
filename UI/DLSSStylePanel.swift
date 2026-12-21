import SwiftUI

struct DLSSStylePanel: View {
    @ObservedObject var settings: EnhancementSettings
    @State private var expanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("NR Style")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.textSecondary)
                    stylePicker
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Scale")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.textSecondary)
                    scaleMenu
                }

                SliderRow(title: "NR Intensity", value: $settings.nrIntensity,
                          defaultValue: 0.65, showReset: true)
                SliderRow(title: "NR Passes", value: $settings.nrPasses,
                          range: 1...4, step: 1, decimals: 0,
                          defaultValue: 1, showReset: true)
                SliderRow(title: "Local Tone Strength", value: $settings.localToneStrength,
                          defaultValue: 0.40, showReset: true)
                SliderRow(title: "Local Structure Strength", value: $settings.localStructureStrength,
                          defaultValue: 0.55, showReset: true)
                SliderRow(title: "Skin Structure Strength", value: $settings.skinStructureStrength,
                          defaultValue: 0.35, showReset: true)

                Toggle(isOn: $settings.automaticMask) {
                    Text("Automatic Mask")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .toggleStyle(.switch)
                .tint(AppTheme.accent)
                .padding(.top, 4)
            }
            .padding(.top, 12)
        } label: {
            panelHeader("DLSS Neural Model")
        }
        .padding(AppTheme.panelPadding)
        .background(AppTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.corner, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 1)
        )
        .onChange(of: settings.nrStyle) { _, style in
            settings.applyStylePreset(style)
        }
    }

    private var stylePicker: some View {
        HStack(spacing: 0) {
            ForEach(NRStyle.allCases, id: \.self) { style in
                let selected = settings.nrStyle == style
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        settings.nrStyle = style
                    }
                } label: {
                    Text(style.rawValue)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? AppTheme.textPrimary : AppTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(selected ? AppTheme.segmentFill : AppTheme.segmentIdle)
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

    private var scaleMenu: some View {
        Menu {
            ForEach(ScaleFactor.allCases) { s in
                Button(s.rawValue) { settings.scale = s }
            }
        } label: {
            HStack {
                Text(settings.scale.rawValue)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(AppTheme.field)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cornerSmall, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.cornerSmall, style: .continuous)
                    .stroke(AppTheme.borderStrong, lineWidth: 1)
            )
        }
        .menuStyle(.borderlessButton)
    }

    private func panelHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(AppTheme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
