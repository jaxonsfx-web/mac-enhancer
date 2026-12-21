import SwiftUI

struct PreviewView: View {
    @ObservedObject var engine: EnhancementEngine
    @State private var showOriginal = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if let img = displayImage {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 48))
                            .foregroundStyle(.secondary)
                        Text("Import an image or video to begin")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)

            HStack(spacing: 16) {
                Toggle(isOn: $showOriginal) {
                    Text(showOriginal ? "Original" : "Enhanced")
                        .font(.subheadline)
                }
                .toggleStyle(.switch)
                .tint(AppTheme.accent)

                Spacer()

                if let label = engine.resolutionLabel {
                    Text(label)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if engine.hasNeuralModel {
                    Label("Neural", systemImage: "cpu")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.accent)
                } else {
                    Label("Classical", systemImage: "paintbrush.pointed")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(AppTheme.panel)
        }
    }

    private var displayImage: NSImage? {
        showOriginal ? engine.originalImage : (engine.enhancedImage ?? engine.originalImage)
    }
}
