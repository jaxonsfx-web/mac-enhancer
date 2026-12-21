import CoreML
import CoreImage
import CoreGraphics
import AppKit
import Vision

/// Tiled Real-ESRGAN-style inference for Apple Silicon.
/// Expects models produced by Tools/convert_model.py (ImageType RGB 256² → 1024²)
/// or compatible community packages. Falls back to Lanczos when no model is present.
final class CoreMLUpscaler {

    private var model: MLModel?
    private var modelInputName = "image"
    private var modelOutputName = "output"
    private var modelTile: Int = 256
    private var modelScale: Int = 4

    private var preferNeuralEngine = true
    private var tileSize = 256
    private var overlap = 16

    private let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false
    ])

    var isAvailable: Bool { model != nil }

    init() {
        loadModel()
    }

    func reload() {
        model = nil
        loadModel()
    }

    func configure(preferNeuralEngine: Bool, tileSize: Int, overlap: Int) {
        self.preferNeuralEngine = preferNeuralEngine
        self.tileSize = max(64, tileSize)
        self.overlap = max(8, overlap)
        if model != nil {
            loadModel()
        }
    }

    private func loadModel() {
        let names = [
            "RealESRGAN",
            "realesr-general-x4v3",
            "realesr-general-wdn-x4v3",
            "RealESRGAN_x4",
            "realesrgan-x4plus"
        ]

        var candidates: [URL] = []
        for name in names {
            if let u = Bundle.main.url(forResource: name, withExtension: "mlmodelc") {
                candidates.append(u)
            }
            if let u = Bundle.main.url(forResource: name, withExtension: "mlpackage") {
                candidates.append(u)
            }
        }

        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let dir = support.appendingPathComponent("NeuralEnhancer/Models", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                candidates.append(contentsOf: files.filter {
                    $0.pathExtension == "mlmodelc" || $0.pathExtension == "mlpackage"
                })
            }
        }

        for url in candidates {
            do {
                let config = MLModelConfiguration()
                config.computeUnits = preferNeuralEngine ? .cpuAndNeuralEngine : .cpuAndGPU
                let m = try MLModel(contentsOf: url, configuration: config)
                model = m
                inspect(m)
                print("[CoreMLUpscaler] Loaded \(url.lastPathComponent)  tile=\(modelTile)  scale≈\(modelScale)")
                return
            } catch {
                print("[CoreMLUpscaler] Skip \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        print("[CoreMLUpscaler] No model — classical Lanczos fallback active")
    }

    private func inspect(_ m: MLModel) {
        let desc = m.modelDescription
        if let input = desc.inputDescriptionsByName.values.first {
            modelInputName = input.name
            if let c = input.imageConstraint {
                modelTile = c.pixelsWide
            }
        }
        if let output = desc.outputDescriptionsByName.values.first {
            modelOutputName = output.name
            if let c = output.imageConstraint {
                if modelTile > 0 {
                    modelScale = max(1, c.pixelsWide / modelTile)
                }
            }
        }
    }

    func upscale(
        _ image: CGImage,
        scale: Float,
        intensity: Float,
        useTiling: Bool
    ) async -> CGImage? {

        guard let classical = lanczos(image, scale: scale) else { return nil }

        guard model != nil else { return classical }

        let neural: CGImage?
        if abs(scale - Float(modelScale)) < 0.1 {
            neural = await tiledInference(image, useTiling: useTiling)
        } else if scale > 1.0 && scale < Float(modelScale) {
            if let full = await tiledInference(image, useTiling: useTiling) {
                let factor = scale / Float(modelScale)
                neural = lanczos(full, scale: factor)
            } else {
                neural = nil
            }
        } else {
            neural = nil
        }

        guard let neural else { return classical }
        return blend(neural: neural, classical: classical, intensity: intensity) ?? classical
    }

    private func tiledInference(_ image: CGImage, useTiling: Bool) async -> CGImage? {
        guard let model else { return nil }

        let srcW = image.width
        let srcH = image.height
        let outW = srcW * modelScale
        let outH = srcH * modelScale

        if !useTiling || (srcW <= modelTile && srcH <= modelTile) {
            return await inferTile(image, model: model)
        }

        guard let destCtx = makeContext(width: outW, height: outH) else { return nil }

        let step = max(8, modelTile - overlap)
        var y = 0
        while y < srcH {
            var x = 0
            while x < srcW {
                let tileW = min(modelTile, srcW - x)
                let tileH = min(modelTile, srcH - y)

                guard let tile = extractPaddedTile(from: image, x: x, y: y, tw: tileW, th: tileH, padTo: modelTile),
                      let up = await inferTile(tile, model: model) else {
                    x += step
                    continue
                }

                let validW = tileW * modelScale
                let validH = tileH * modelScale
                let destX = x * modelScale
                let destY = y * modelScale

                if let cropped = crop(up, width: validW, height: validH) {
                    destCtx.draw(cropped, in: CGRect(x: destX, y: destY, width: validW, height: validH))
                }

                x += step
                await Task.yield()
            }
            y += step
        }

        return destCtx.makeImage()
    }

    private func inferTile(_ tile: CGImage, model: MLModel) async -> CGImage? {
        let inputCG: CGImage
        if tile.width != modelTile || tile.height != modelTile {
            guard let resized = lanczos(tile, scale: Float(modelTile) / Float(max(tile.width, 1))) else { return nil }
            guard let forced = forceSize(resized, width: modelTile, height: modelTile) else { return nil }
            inputCG = forced
        } else {
            inputCG = tile
        }

        do {
            let provider = try MLFeatureValue(cgImage: inputCG,
                                              pixelsWide: modelTile,
                                              pixelsHigh: modelTile,
                                              pixelFormatType: kCVPixelFormatType_32BGRA,
                                              options: [:])
            let input = try MLDictionaryFeatureProvider(dictionary: [modelInputName: provider])
            let out = try await model.prediction(from: input)

            if let fv = out.featureValue(for: modelOutputName) {
                if let buf = fv.imageBufferValue {
                    return cgImage(from: buf)
                }
            }
        } catch {
            print("[CoreMLUpscaler] tile inference error: \(error.localizedDescription)")
        }
        return nil
    }

    private func lanczos(_ image: CGImage, scale: Float) -> CGImage? {
        let ci = CIImage(cgImage: image)
        guard let f = CIFilter(name: "CILanczosScaleTransform") else { return nil }
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(scale, forKey: kCIInputScaleKey)
        f.setValue(1.0, forKey: kCIInputAspectRatioKey)
        guard let out = f.outputImage else { return nil }
        return ciContext.createCGImage(out, from: out.extent)
    }

    private func blend(neural: CGImage, classical: CGImage, intensity: Float) -> CGImage? {
        let t = CGFloat(max(0, min(1, intensity)))
        let n = CIImage(cgImage: neural)
        let c = CIImage(cgImage: classical)
        let extent = n.extent
        let cScaled = c.transformed(by: CGAffineTransform(
            scaleX: extent.width / c.extent.width,
            y: extent.height / c.extent.height
        ))
        let mixed = n.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: cScaled,
            kCIInputTimeKey: 1.0 - t
        ])
        return ciContext.createCGImage(mixed, from: extent)
    }

    private func extractPaddedTile(from image: CGImage, x: Int, y: Int, tw: Int, th: Int, padTo: Int) -> CGImage? {
        guard let ctx = makeContext(width: padTo, height: padTo) else { return nil }
        if let cropped = image.cropping(to: CGRect(x: x, y: y, width: tw, height: th)) {
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: tw, height: th))
        }
        return ctx.makeImage()
    }

    private func crop(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        let w = min(width, image.width)
        let h = min(height, image.height)
        return image.cropping(to: CGRect(x: 0, y: 0, width: w, height: h))
    }

    private func forceSize(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard let ctx = makeContext(width: width, height: height) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    private func makeContext(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    private func cgImage(from buffer: CVPixelBuffer) -> CGImage? {
        let ci = CIImage(cvPixelBuffer: buffer)
        return ciContext.createCGImage(ci, from: ci.extent)
    }
}
