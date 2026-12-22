import SwiftUI

struct DLSSStylePanel: View {
    @ObservedObject var settings: EnhancementSettings
    @State private var expanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Enhancement Profile")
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
                          defaultValue: 0.38, showReset: true)
                control("NR Passes", value: $settings.nrPasses, range: 1...4, step: 1)
                Divider()
                panelHeader("Local detail")
                control("Local tone strength", value: $settings.localToneStrength)
                control("Local structure strength", value: $settings.localStructureStrength)
                control("Skin structure strength", value: $settings.skinStructureStrength)
                Divider()
                panelHeader("Composition settings")
                control("NR colour strength", value: $settings.nrColourStrength)
                control("Tone preservation", value: $settings.tonePreservation)
                control("Face / skin protection", value: $settings.faceSkinProtection)
                control("Grain preservation", value: $settings.grainPreservation)
                control("Mask feather", value: $settings.maskFeather)
            }
            .padding(.top, 12)
        } label: {
            panelHeader("Real-ESRGAN Neural Model")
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

    private func control(_ name: String, value: Binding<Double>, range: ClosedRange<Double> = 0...1, step: Double = 0.01) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name).font(.system(size: 12)).foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Text(step == 1 ? String(Int(value.wrappedValue)) : String(format: "%.2f", value.wrappedValue))
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(AppTheme.textTertiary)
            }
            Slider(value: value, in: range, step: step)
                .tint(AppTheme.accent)
        }
    }

    private var stylePicker: some View {
        HStack(spacing: 0) {
            ForEach(Array(NRStyle.allCases), id: \.rawValue) { (style: NRStyle) in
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
                        .background(selected ? AppTheme.segmentFill : AppTheme.field)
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
