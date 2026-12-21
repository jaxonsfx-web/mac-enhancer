import SwiftUI

struct PreviewView: View {
    @ObservedObject var engine: EnhancementEngine
    @State private var showOriginal = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black
                if let img = displayImage {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .shadow(color: .black.opacity(0.45), radius: 24, y: 8)
                        .padding(20)
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 44, weight: .light))
                            .foregroundStyle(AppTheme.textTertiary)
                        Text("Import an image or video to begin")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.textSecondary)
                        Text("Drop media or use Import in the sidebar")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 16) {
                HStack(spacing: 8) {
                    Text("Original")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(showOriginal ? AppTheme.textPrimary : AppTheme.textTertiary)
                    Toggle("", isOn: $showOriginal)
                        .toggleStyle(.switch)
                        .tint(AppTheme.accent)
                        .labelsHidden()
                        .controlSize(.small)
                    Text("Enhanced")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(!showOriginal ? AppTheme.textPrimary : AppTheme.textTertiary)
                }

                Spacer()

                if let label = engine.resolutionLabel {
                    Text(label)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(AppTheme.field)
                        .clipShape(Capsule())
                }

                Label(
                    engine.hasNeuralModel ? "Neural" : "Classical",
                    systemImage: engine.hasNeuralModel ? "cpu" : "paintbrush.pointed"
                )
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(engine.hasNeuralModel ? AppTheme.accent : AppTheme.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background((engine.hasNeuralModel ? AppTheme.accent : AppTheme.textSecondary).opacity(0.12))
                .clipShape(Capsule())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(AppTheme.panel)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(AppTheme.border)
                    .frame(height: 1)
            }
        }
    }

    private var displayImage: NSImage? {
        showOriginal ? engine.originalImage : (engine.enhancedImage ?? engine.originalImage)
    }
}
