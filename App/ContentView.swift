import SwiftUI

struct ContentView: View {
    @StateObject private var settings = EnhancementSettings()
    @StateObject private var engine = EnhancementEngine()

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 380)
                .background(
                    LinearGradient(
                        colors: [AppTheme.background, AppTheme.panel.opacity(0.5)],
                        startPoint: .top, endPoint: .bottom
                    )
                )

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [AppTheme.accent.opacity(0.25), AppTheme.accentPink.opacity(0.15)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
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
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 14)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    tipBanner
                    DLSSStylePanel(settings: settings)
                    CompositionMaskingPanel(settings: settings)
                    PerformancePanel(settings: settings)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }

            Divider().overlay(AppTheme.border)

            actionBar
                .padding(16)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [AppTheme.accent, AppTheme.accentPink],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 36, height: 36)
                    .shadow(color: AppTheme.accentGlow, radius: 10, y: 2)
                Image(systemName: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Neural Enhancer")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
                Text("Apple Silicon visual AI")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(engine.hasNeuralModel ? AppTheme.success : AppTheme.textTertiary)
                    .frame(width: 7, height: 7)
                Text(engine.hasNeuralModel ? "Neural" : "Classical")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(engine.hasNeuralModel ? AppTheme.success : AppTheme.textTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(AppTheme.field)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(AppTheme.border, lineWidth: 1))
        }
    }

    private var tipBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb.fill")
                .font(.system(size: 13))
                .foregroundStyle(AppTheme.accent)
            Text("Tip: Scale 2× or 4× gives the strongest AI look. Intensity near 1.0 is sharper.")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(AppTheme.accent.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppTheme.accent.opacity(0.2), lineWidth: 1)
        )
    }

    private var actionBar: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button { engine.importMedia() } label: {
                    Label("Import", systemImage: "photo.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NESecondaryCuteButtonStyle())

                Button {
                    Task { await engine.process(settings: settings) }
                } label: {
                    Label(engine.isProcessing ? "Working…" : "Enhance", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NEPrimaryCuteButtonStyle())
                .disabled(engine.isProcessing || engine.originalImage == nil)
                .opacity(engine.isProcessing || engine.originalImage == nil ? 0.45 : 1)

                Button { engine.export() } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NESecondaryCuteButtonStyle())
                .disabled(engine.enhancedImage == nil)
                .opacity(engine.enhancedImage == nil ? 0.45 : 1)
            }

            if engine.isProcessing {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: engine.progress)
                        .tint(AppTheme.accent)
                    Text(engine.status)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                }
            } else if !engine.status.isEmpty {
                Text(engine.status)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let error = engine.lastError {
                Text(error)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.red.opacity(0.9))
            }
        }
    }
}

struct NEPrimaryCuteButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(Color.black.opacity(0.88))
            .padding(.vertical, 11)
            .background(
                LinearGradient(
                    colors: [AppTheme.accent, AppTheme.accentSoft],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: AppTheme.accentGlow, radius: configuration.isPressed ? 2 : 10, y: 3)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct NESecondaryCuteButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(AppTheme.textPrimary)
            .padding(.vertical, 11)
            .background(AppTheme.field)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AppTheme.borderStrong, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
