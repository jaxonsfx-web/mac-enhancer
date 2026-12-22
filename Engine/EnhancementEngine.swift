import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CoreGraphics

@MainActor
final class EnhancementEngine: ObservableObject {
    @Published var originalImage: NSImage?
    @Published var enhancedImage: NSImage?
    @Published var isProcessing = false
    @Published var progress: Double = 0
    @Published var status = ""
    @Published var resultURL: URL?
    @Published var resolutionLabel: String?
    @Published var lastError: String?
    @Published var hasNeuralModel = false

    private var lastSettings: EnhancementSettings?
    private let upscaler = CoreMLUpscaler()
    private let videoPipeline = VideoPipeline()

    init() {
        refreshModelStatus()
    }

    func refreshModelStatus() {
        hasNeuralModel = upscaler.hasInstalledModel
    }

    func importMedia() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            .png, .jpeg, .tiff, .heic, .gif,
            .mpeg4Movie, .quickTimeMovie
        ]
        panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in self?.load(url: url) }
        }
    }

    private func load(url: URL) {
        lastError = nil
        resultURL = nil
        enhancedImage = nil
        originalImage = nil
        resolutionLabel = nil
        videoPipeline.sourceURL = nil

        let ext = url.pathExtension.lowercased()
        if ["mp4", "mov", "m4v"].contains(ext) {
            status = "Video loaded — preview a frame or export the full clip"
            videoPipeline.sourceURL = url
            Task {
                if let preview = await videoPipeline.firstFrame(from: url) {
                    originalImage = preview
                    enhancedImage = preview
                    if let cg = preview.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                        resolutionLabel = "\(cg.width)×\(cg.height) (video)"
                    }
                } else {
                    lastError = "Could not read the first video frame."
                }
            }
        } else if let image = NSImage(contentsOf: url),
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            originalImage = image
            enhancedImage = image
            resolutionLabel = "\(cg.width)×\(cg.height)"
            status = "Image loaded"
        } else {
            lastError = "Could not open this file."
        }
    }

    func process(settings: EnhancementSettings) async {
        guard let original = originalImage,
              let cgOriginal = original.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            lastError = "No media loaded — tap Import first."
            return
        }

        lastSettings = settings
        isProcessing = true
        progress = 0
        lastError = nil
        status = "Preparing Real-ESRGAN model…"
        upscaler.configure(
            preferNeuralEngine: true,
            tileSize: settings.tileSize,
            overlap: settings.tileOverlap
        )

        do {
            try await upscaler.ensureModelAvailable()
            hasNeuralModel = true
            status = "Running Real-ESRGAN on Apple Neural Engine…"
            let enhanced = await upscaler.upscale(
                cgOriginal,
                scale: settings.scale.multiplier,
                intensity: settings.effectiveIntensity,
                useTiling: true,
                composition: settings.composition
            )
            guard let enhanced else {
                throw EnhancementError.inferenceFailed
            }
            try Task.checkCancellation()
            enhancedImage = NSImage(
                cgImage: enhanced,
                size: NSSize(width: enhanced.width, height: enhanced.height)
            )
            resolutionLabel = "\(enhanced.width)×\(enhanced.height)" +
                (videoPipeline.sourceURL != nil ? " (video preview)" : "")
            progress = 1
            status = "Real-ESRGAN enhancement complete"
        } catch is CancellationError {
            status = "Cancelled"
        } catch {
            lastError = error.localizedDescription
            status = "Enhancement failed"
            hasNeuralModel = upscaler.hasInstalledModel
        }
        isProcessing = false
    }

    func export() {
        if videoPipeline.sourceURL != nil {
            enhanceAndExportVideo(settings: lastSettings ?? EnhancementSettings())
            return
        }
        guard let image = enhancedImage else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.nameFieldStringValue = "enhanced.png"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            if let tiff = image.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let data = rep.representation(using: .png, properties: [:]) {
                do {
                    try data.write(to: url)
                    Task { @MainActor [weak self] in
                        self?.resultURL = url
                        self?.status = "Exported → \(url.lastPathComponent)"
                    }
                } catch {
                    Task { @MainActor [weak self] in
                        self?.lastError = "Export failed: \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    func enhanceAndExportVideo(settings: EnhancementSettings) {
        guard videoPipeline.sourceURL != nil else {
            lastError = "No video loaded."
            return
        }
        lastSettings = settings
        isProcessing = true
        progress = 0
        lastError = nil
        status = "Preparing Real-ESRGAN model…"
        upscaler.configure(
            preferNeuralEngine: true,
            tileSize: settings.tileSize,
            overlap: settings.tileOverlap
        )

        Task { @MainActor in
            do {
                try await upscaler.ensureModelAvailable()
                hasNeuralModel = true
                status = "Rendering video with Real-ESRGAN…"
                let output = await videoPipeline.processVideo(
                    scale: settings.scale.multiplier,
                    maxFrames: nil,
                    enhance: { [upscaler] frame, _ in
                        await upscaler.upscale(
                            frame,
                            scale: settings.scale.multiplier,
                            intensity: settings.effectiveIntensity,
                            useTiling: true,
                            composition: settings.composition
                        )
                    },
                    progress: { [self] value, message in
                        progress = value.isFinite ? min(1, max(0, value)) : 0
                        status = message
                    }
                )
                isProcessing = false
                if let output {
                    resultURL = output
                    status = "Enhanced video saved — opening in Finder"
                    NSWorkspace.shared.activateFileViewerSelecting([output])
                } else {
                    lastError = "Video export failed. Try a shorter clip or a lower output scale."
                    status = "Video export failed"
                }
            } catch {
                isProcessing = false
                lastError = error.localizedDescription
                status = "Video enhancement failed"
                hasNeuralModel = upscaler.hasInstalledModel
            }
        }
    }
}

private enum EnhancementError: LocalizedError {
    case inferenceFailed
    var errorDescription: String? {
        "Real-ESRGAN could not process this image. Try a smaller image or another performance preset."
    }
}
