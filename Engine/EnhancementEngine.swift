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

    private let metal = MetalProcessor()
    private let upscaler = CoreMLUpscaler()
    private let maskGen = MaskGenerator()
    private let videoPipeline = VideoPipeline()

    private var processTask: Task<Void, Never>?

    init() {
        hasNeuralModel = upscaler.isAvailable
    }

    func refreshModelStatus() {
        upscaler.reload()
        hasNeuralModel = upscaler.isAvailable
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
            status = "Video loaded — Process enhances the preview frame; Export runs full timeline"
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
            lastError = "No image loaded"
            return
        }

        processTask?.cancel()
        isProcessing = true
        progress = 0
        lastError = nil
        status = "Generating mask…"

        let intensity = settings.effectiveIntensity
        let passes = settings.passes
        let scale = settings.scale.multiplier
        let tileSize = settings.tileSize
        let overlap = settings.tileOverlap
        let preferANE = settings.preferNeuralEngine
        let useTiles = settings.enableTileProcessing
        let metalParams = settings.makeEnhanceParams()

        let mask = await maskGen.makeMask(
            from: cgOriginal,
            automatic: settings.automaticMask,
            custom: settings.customMaskURL,
            feather: settings.effectiveMaskFeather
        )
        progress = 0.12
        if Task.isCancelled { finishCancelled(); return }

        status = scale > 1.01 ? "Neural / scale pass…" : "Preparing…"
        var current = cgOriginal

        if scale > 1.01 {
            upscaler.configure(preferNeuralEngine: preferANE, tileSize: tileSize, overlap: overlap)
            if let upscaled = await upscaler.upscale(
                current,
                scale: scale,
                intensity: intensity,
                useTiling: useTiles
            ) {
                current = upscaled
            }
        }
        progress = 0.50
        if Task.isCancelled { finishCancelled(); return }

        status = "Local enhancement…"
        for pass in 0..<passes {
            if Task.isCancelled { finishCancelled(); return }
            if let result = metal.enhance(image: current, mask: mask, params: metalParams) {
                current = result
            }
            progress = 0.50 + 0.45 * Double(pass + 1) / Double(passes)
        }

        let size = NSSize(width: current.width, height: current.height)
        enhancedImage = NSImage(cgImage: current, size: size)
        resolutionLabel = "\(current.width)×\(current.height)"
        progress = 1.0
        status = "Done"
        isProcessing = false
    }

    private func finishCancelled() {
        status = "Cancelled"
        isProcessing = false
    }

    func export() {
        guard let image = enhancedImage else { return }

        if videoPipeline.sourceURL != nil {
            exportVideo()
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.nameFieldStringValue = "enhanced.png"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            if let tiff = image.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let data = rep.representation(using: .png, properties: [:]) {
                do {
                    try data.write(to: url)
                    Task { @MainActor in
                        self.resultURL = url
                        self.status = "Exported → \(url.lastPathComponent)"
                    }
                } catch {
                    Task { @MainActor in
                        self.lastError = "Export failed: \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    private func exportVideo() {
        isProcessing = true
        status = "Exporting video…"
        progress = 0

        Task {
            let out = await videoPipeline.processVideo(
                settings: EnhancementSettings(),
                enhance: { [weak self] cg, _ in
                    guard let self else { return cg }
                    let s = EnhancementSettings()
                    let mask = await self.maskGen.makeMask(from: cg, automatic: true, custom: nil, feather: 0.25)
                    return self.metal.enhance(image: cg, mask: mask, params: s.makeEnhanceParams()) ?? cg
                },
                progress: { [weak self] p, msg in
                    Task { @MainActor in
                        self?.progress = p
                        self?.status = msg
                    }
                }
            )
            await MainActor.run {
                self.isProcessing = false
                if let out {
                    self.resultURL = out
                    self.status = "Video exported → \(out.lastPathComponent)"
                    NSWorkspace.shared.activateFileViewerSelecting([out])
                } else {
                    self.lastError = "Video export failed"
                }
            }
        }
    }
}
