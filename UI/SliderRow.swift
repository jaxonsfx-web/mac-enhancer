import SwiftUI

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step: Double? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Text(String(format: step == 1 ? "%.0f" : "%.2f", value))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(AppTheme.accent)
            }
            if let step {
                Slider(value: $value, in: range, step: step)
                    .tint(AppTheme.accent)
            } else {
                Slider(value: $value, in: range)
                    .tint(AppTheme.accent)
            }
        }
    }
}
