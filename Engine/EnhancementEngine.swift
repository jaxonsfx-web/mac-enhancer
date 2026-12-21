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
            status = "Video loaded — Process enhances preview; Export runs full timeline"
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
            lastError = "No image loaded — tap Import first"
            return
        }

        processTask?.cancel()
        isProcessing = true
        progress = 0
        lastError = nil
        status = "Generating mask…"

        let intensity = settings.effectiveIntensity
        let passes = max(1, settings.passes)
        var scale = settings.scale.multiplier
        let neuralBoost = hasNeuralModel && scale < 1.01 && intensity > 0.15
        if neuralBoost { scale = 2.0 }

        let tileSize = settings.tileSize
        let overlap = settings.tileOverlap
        let preferANE = settings.preferNeuralEngine
        let useTiles = settings.enableTileProcessing
        let metalParams = settings.makeEnhanceParams()
        let targetSize = CGSize(width: cgOriginal.width, height: cgOriginal.height)

        let mask = await maskGen.makeMask(
            from: cgOriginal,
            automatic: settings.automaticMask,
            custom: settings.customMaskURL,
            feather: settings.effectiveMaskFeather
        )
        progress = 0.10
        if Task.isCancelled { finishCancelled(); return }

        var current = cgOriginal

        if scale > 1.01 && hasNeuralModel {
            status = "Neural upscale…"
            upscaler.configure(preferNeuralEngine: preferANE, tileSize: tileSize, overlap: overlap)
            if let upscaled = await upscaler.upscale(
                current,
                scale: scale,
                intensity: max(intensity, 0.85),
                useTiling: useTiles
            ) {
                current = upscaled
            } else if let scaled = lanczos(current, scale: scale) {
                current = scaled
            }
        } else if scale > 1.01 {
            status = "Scaling…"
            if let scaled = lanczos(current, scale: scale) {
                current = scaled
            }
        }
        progress = 0.55
        if Task.isCancelled { finishCancelled(); return }

        status = "Detail enhancement…"
        for pass in 0..<passes {
            if Task.isCancelled { finishCancelled(); return }
            if let result = metal.enhance(image: current, mask: mask, params: metalParams) {
                current = result
            }
            progress = 0.55 + 0.40 * Double(pass + 1) / Double(passes)
        }

        if neuralBoost {
            status = "Refining…"
            if let back = resize(current, to: targetSize) {
                current = back
                if let result = metal.enhance(image: current, mask: mask, params: metalParams) {
                    current = result
                }
            }
        }

        let size = NSSize(width: current.width, height: current.height)
        enhancedImage = NSImage(cgImage: current, size: size)
        resolutionLabel = "\(current.width)×\(current.height)"
        progress = 1.0
        status = hasNeuralModel ? "Done (neural)" : "Done (classical)"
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
        guard let image = enhancedImage else { return }

        if videoPipeline.sourceURL != nil {
            exportVideo()
            return
        }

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

    private func exportVideo() {
        isProcessing = true
        status = "Exporting video…"
        progress = 0

        Task { @MainActor in
            let out = await videoPipeline.processVideo(
                settings: EnhancementSettings(),
                enhance: { cg, _ in
                    let mask = await self.maskGen.makeMask(from: cg, automatic: true, custom: nil, feather: 0.25)
                    let params = EnhanceParams(
                        intensity: 0.7, localTone: 0.4, localStructure: 0.55,
                        skinStrength: 0.35, colorStrength: 0.5, tonePreserve: 0.6,
                        grainPreserve: 0.35, faceProtect: 0.7, feather: 0.25
                    )
                    return self.metal.enhance(image: cg, mask: mask, params: params) ?? cg
                },
                progress: { p, msg in
                    Task { @MainActor in
                        self.progress = p
                        self.status = msg
                    }
                }
            )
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
