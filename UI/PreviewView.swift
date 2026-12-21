import SwiftUI

struct PreviewView: View {
    @ObservedObject var engine: EnhancementEngine
    @State private var showOriginal = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                RadialGradient(
                    colors: [Color(red: 0.10, green: 0.10, blue: 0.13), AppTheme.background],
                    center: .center, startRadius: 40, endRadius: 500
                )
                if let img = displayImage {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .shadow(color: .black.opacity(0.5), radius: 28, y: 12)
                        .padding(28)
                        .animation(.easeInOut(duration: 0.2), value: showOriginal)
                } else {
                    VStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .fill(AppTheme.panel)
                                .frame(width: 72, height: 72)
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(AppTheme.accent.opacity(0.8))
                        }
                        Text("Drop in a photo or video")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("Import → tweak settings → Enhance")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 14) {
                HStack(spacing: 8) {
                    Text("Original")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(showOriginal ? AppTheme.textPrimary : AppTheme.textTertiary)
                    Toggle("", isOn: $showOriginal)
                        .toggleStyle(.switch)
                        .tint(AppTheme.accentPink)
                        .labelsHidden()
                        .controlSize(.small)
                    Text("Enhanced")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(!showOriginal ? AppTheme.textPrimary : AppTheme.textTertiary)
                }

                Spacer()

                if let label = engine.resolutionLabel {
                    Text(label)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AppTheme.field)
                        .clipShape(Capsule())
                }

                Label(
                    engine.hasNeuralModel ? "Neural AI" : "Classical",
                    systemImage: engine.hasNeuralModel ? "cpu" : "paintbrush.pointed"
                )
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(engine.hasNeuralModel ? AppTheme.accent : AppTheme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background((engine.hasNeuralModel ? AppTheme.accent : AppTheme.textSecondary).opacity(0.12))
                .clipShape(Capsule())
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(AppTheme.panel.opacity(0.95))
            .overlay(alignment: .top) {
                Rectangle().fill(AppTheme.border).frame(height: 1)
            }
        }
    }

    private var displayImage: NSImage? {
        showOriginal ? engine.originalImage : (engine.enhancedImage ?? engine.originalImage)
    }
}
