import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CoreGraphics
import DLSSMLX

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

    private let mlxProcessor = MLXEnhancementProcessor()
    private let videoPipeline = VideoPipeline()

    private var processTask: Task<Void, Never>?

    init() {
        Task { [weak self] in
            guard let self else { return }
            let available = await self.mlxProcessor.isModelAvailable()
            self.hasNeuralModel = available
        }
    }

    func refreshModelStatus() {
        Task { [weak self] in
            guard let self else { return }
            let available = await self.mlxProcessor.isModelAvailable()
            self.hasNeuralModel = available
        }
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
            Task { @MainActor in
                self?.load(url: url)
            }
        }
    }

    private func load(url: URL) {
        lastError = nil
        resultURL = nil
        enhancedImage = nil
        videoPipeline.sourceURL = nil

        let ext = url.pathExtension.lowercased()
        if ["mp4", "mov", "m4v"].contains(ext) {
            status = "Video loaded — Preview frame = Enhance · Full clip = Export video"
            videoPipeline.sourceURL = url
            Task {
                if let preview = await videoPipeline.firstFrame(from: url) {
                    originalImage = preview
                    enhancedImage = preview
                    if let cg = preview.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                        resolutionLabel = "\(cg.width)×\(cg.height) (video)"
                    }
                }
            }
        } else if let img = NSImage(contentsOf: url),
                  let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            originalImage = img
            enhancedImage = img
            resolutionLabel = "\(cg.width)×\(cg.height)"
            status = "Image loaded"
        } else {
            lastError = "Could not open file"
        }
    }

    func process(settings: EnhancementSettings) async {
        guard let original = originalImage,
              let cgOriginal = original.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            lastError = "No media loaded — tap Import first"
            return
        }
        processTask?.cancel()
        lastSettings = settings
        isProcessing = true
        progress = 0
        lastError = nil
        status = "Loading MLX neural renderer…"
        let options = MLXEnhancementOptions(settings: settings)
        let temporal = videoPipeline.sourceURL != nil
        do {
            var enhanced = try await mlxProcessor.process(cgOriginal, timestamp: 0, options: options, temporal: temporal)
            try Task.checkCancellation()
            if settings.scale.multiplier > 1 {
                enhanced = resize(enhanced, to: CGSize(
                    width: Int(Float(enhanced.width) * settings.scale.multiplier),
                    height: Int(Float(enhanced.height) * settings.scale.multiplier)
                )) ?? enhanced
            }
            enhancedImage = NSImage(cgImage: enhanced, size: NSSize(width: enhanced.width, height: enhanced.height))
            resolutionLabel = "\(enhanced.width)×\(enhanced.height)" + (temporal ? " (MLX video frame)" : "")
            progress = 1
            status = "MLX neural rendering complete"
            hasNeuralModel = true
        } catch is CancellationError {
            finishCancelled()
        } catch {
            lastError = error.localizedDescription
            status = "MLX neural rendering failed"
            hasNeuralModel = await mlxProcessor.isModelAvailable()
        }
        isProcessing = false
    }

    private func finishCancelled() {
        status = "Cancelled"
        isProcessing = false
    }

    private func lanczos(_ image: CGImage, scale: Float) -> CGImage? {
        let w = max(1, Int(Float(image.width) * scale))
        let h = max(1, Int(Float(image.height) * scale))
        return resize(image, to: CGSize(width: w, height: h))
    }

    private func resize(_ image: CGImage, to size: CGSize) -> CGImage? {
        let w = Int(size.width)
        let h = Int(size.height)
        guard w > 0, h > 0 else { return nil }
        guard let ctx = CGContext(
            data: nil, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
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
            guard response == .OK, let url = panel.url else { return }
            guard let self else { return }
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

    /// Full-timeline video enhancement using one persistent MLX temporal stream.
    func enhanceAndExportVideo(settings: EnhancementSettings) {
        guard videoPipeline.sourceURL != nil else {
            lastError = "No video loaded"
            return
        }
        lastSettings = settings
        isProcessing = true
        status = "Starting MLX neural video render…"
        progress = 0
        let options = MLXEnhancementOptions(settings: settings)
        Task { @MainActor in
            await self.mlxProcessor.resetSequence()
            let out = await self.videoPipeline.processVideo(
                scale: settings.scale.multiplier,
                maxFrames: nil,
                enhance: { [processor = self.mlxProcessor] cg, timestamp in
                    try? await processor.process(cg, timestamp: timestamp, options: options, temporal: true)
                },
                progress: { p, msg in
                    self.progress = p.isFinite ? min(1, max(0, p)) : 0
                    self.status = msg
                }
            )
            self.isProcessing = false
            if let out {
                self.resultURL = out
                self.status = "MLX video saved — check Finder"
                NSWorkspace.shared.activateFileViewerSelecting([out])
            } else {
                self.lastError = "MLX video export failed. Check that NR.dlss is installed and try a shorter clip."
            }
            await self.mlxProcessor.resetSequence()
        }
    }
}
