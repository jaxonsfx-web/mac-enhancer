import SwiftUI

struct ContentView: View {
    @StateObject private var settings = EnhancementSettings()
    @StateObject private var engine = EnhancementEngine()

    var body: some View {
        HStack(spacing: 0) {
            // Settings column
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    DLSSStylePanel(settings: settings)
                    CompositionMaskingPanel(settings: settings)
                    PerformancePanel(settings: settings)

                    actionButtons
                    statusBlock
                }
                .padding(16)
            }
            .frame(width: 360)
            .background(AppTheme.background)

            Divider().background(Color.white.opacity(0.08))

            PreviewView(engine: engine)
                .background(Color.black)
        }
        .background(AppTheme.background)
        .onAppear {
            engine.refreshModelStatus()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Neural Enhancer")
                .font(.title2.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text("Apple Silicon visual enhancement")
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
        }
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            Button {
                engine.importMedia()
            } label: {
                Label("Import Image / Video", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(AppTheme.accent)

            Button {
                Task { await engine.process(settings: settings) }
            } label: {
                Label(engine.isProcessing ? "Processing…" : "Process",
                      systemImage: "wand.and.stars")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(AppTheme.accent)
            .disabled(engine.isProcessing || engine.originalImage == nil)

            Button {
                engine.export()
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(engine.enhancedImage == nil)
        }
    }

    private var statusBlock: some View {
        Group {
            if engine.isProcessing {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: engine.progress)
                        .tint(AppTheme.accent)
                    Text(engine.status)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            if let error = engine.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
