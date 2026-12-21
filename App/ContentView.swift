import SwiftUI

struct ContentView: View {
    @StateObject private var settings = EnhancementSettings()
    @StateObject private var engine = EnhancementEngine()

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 400)
                .background(AppTheme.background)

            Rectangle()
                .fill(AppTheme.border)
                .frame(width: 1)

            PreviewView(engine: engine)
                .background(AppTheme.background)
        }
        .background(AppTheme.background)
        .onAppear { engine.refreshModelStatus() }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    DLSSStylePanel(settings: settings)
                    CompositionMaskingPanel(settings: settings)
                    PerformancePanel(settings: settings)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }

            Divider().background(AppTheme.border)

            actionBar
                .padding(16)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Neural Enhancer")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text("Apple Silicon visual enhancement")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            Spacer()
            Circle()
                .fill(engine.hasNeuralModel ? AppTheme.accent : AppTheme.textTertiary)
                .frame(width: 8, height: 8)
                .help(engine.hasNeuralModel ? "Core ML model loaded" : "Classical path only")
        }
    }

    private var actionBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    engine.importMedia()
                } label: {
                    Label("Import", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NEPrimaryButtonStyle())

                Button {
                    Task { await engine.process(settings: settings) }
                } label: {
                    Label(engine.isProcessing ? "Processing…" : "Process",
                          systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NEPrimaryButtonStyle())
                .disabled(engine.isProcessing || engine.originalImage == nil)
                .opacity(engine.isProcessing || engine.originalImage == nil ? 0.5 : 1)

                Button {
                    engine.export()
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NESecondaryButtonStyle())
                .disabled(engine.enhancedImage == nil)
                .opacity(engine.enhancedImage == nil ? 0.45 : 1)
            }

            if engine.isProcessing {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: engine.progress)
                        .tint(AppTheme.accent)
                    Text(engine.status)
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                }
            }

            if let error = engine.lastError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.red.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct NEPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.black.opacity(0.9))
            .padding(.vertical, 10)
            .background(
                LinearGradient(
                    colors: [
                        AppTheme.accent,
                        AppTheme.accentSoft
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cornerSmall, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .shadow(color: AppTheme.accent.opacity(0.25), radius: configuration.isPressed ? 2 : 6, y: 2)
    }
}
