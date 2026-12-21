import SwiftUI

/// Reference-style slider: title left, value right, cyan track, optional reset badge.
struct SliderRow: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step: Double? = nil
    var decimals: Int = 2
    var unit: String = ""
    var defaultValue: Double? = nil
    var showReset: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer(minLength: 8)
                if showReset, let def = defaultValue, abs(value - def) > 0.001 {
                    Text("R")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(AppTheme.accent.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { value = def } }
                        .help("Reset to default")
                }
                Text(formatted)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(minWidth: 44, alignment: .trailing)
            }

            Group {
                if let step {
                    Slider(value: $value, in: range, step: step)
                } else {
                    Slider(value: $value, in: range)
                }
            }
            .tint(AppTheme.accent)
            .controlSize(.small)
        }
        .padding(.vertical, 2)
    }

    private var formatted: String {
        if unit == "px" {
            return String(format: "%.0f px", value)
        }
        if step == 1 {
            return String(format: "%.0f", value)
        }
        let fmt = "%.\(decimals)f"
        return String(format: fmt, value) + (unit.isEmpty ? "" : " \(unit)")
    }
}
