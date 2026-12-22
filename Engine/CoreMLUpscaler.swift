import Foundation
import CoreML
import CoreImage
import CoreGraphics
import AppKit
import CoreVideo
import CryptoKit

/// Downloads and runs the BSD-licensed Real-ESRGAN x4plus Core ML model.
/// The model is stored outside the app bundle and is fetched on first use.
@MainActor
final class CoreMLUpscaler {
    private static let modelURL = URL(string:
        "https://huggingface.co/VincentGOURBIN/RealESRGAN-CoreML/resolve/8f9e9a2e073702f862af77f4d9872eb69eab8c28/RealESRGAN-x4plus.mlpackage.zip"
    )!
    private static let archiveSHA256 =
        "61d44a58bb8549a0c0485c95d2b384c598b48a648231206b3e7c2ac221e64599"

    private var model: MLModel?
    private var modelInputName = "image"
    private var modelOutputName = "output"
    private var modelTile = 256
    private var tensorInput = false
    private let modelScale = 4
    private var preferNeuralEngine = true
    private var tileSize = 256
    private var overlap = 24

    private let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false
    ])

    var isAvailable: Bool { model != nil }

    var hasInstalledModel: Bool {
        let directory = modelsDirectory
        return [
            directory.appendingPathComponent("RealESRGAN_x4plus.mlmodelc"),
            directory.appendingPathComponent("RealESRGAN_x4plus.mlpackage"),
            directory.appendingPathComponent("RealESRGAN-x4plus.mlpackage.zip")
        ].contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    private var modelsDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NeuralEnhancer/Models", isDirectory: true)
    }

    /// Loads an existing model or downloads and installs it on first launch.
    func ensureModelAvailable() async throws {
        if model != nil { return }
        try FileManager.default.createDirectory(
            at: modelsDirectory, withIntermediateDirectories: true
        )

        let compiledURL = modelsDirectory.appendingPathComponent("RealESRGAN_x4plus.mlmodelc")
        if FileManager.default.fileExists(atPath: compiledURL.path) {
            try loadCompiledModel(at: compiledURL)
            return
        }

        let packageURL = modelsDirectory.appendingPathComponent("RealESRGAN_x4plus.mlpackage")
        if FileManager.default.fileExists(atPath: packageURL.path) {
            try await compileAndLoad(packageURL, compiledURL: compiledURL)
            return
        }

        let archiveURL = modelsDirectory.appendingPathComponent("RealESRGAN-x4plus.mlpackage.zip")
        let request = URLRequest(url: Self.modelURL)
        let (temporaryURL, response) = try await URLSession.shared.download(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ModelInstallError.downloadFailed("The model host returned HTTP \(http.statusCode).")
        }

        let digest = SHA256.hash(data: try Data(contentsOf: temporaryURL))
            .map { String(format: "%02x", $0) }.joined()
        guard digest == Self.archiveSHA256 else {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw ModelInstallError.checksumMismatch
        }
        try? FileManager.default.removeItem(at: archiveURL)
        try FileManager.default.moveItem(at: temporaryURL, to: archiveURL)

        let extractionDirectory = modelsDirectory.appendingPathComponent("model-extract", isDirectory: true)
        try? FileManager.default.removeItem(at: extractionDirectory)
        try FileManager.default.createDirectory(
            at: extractionDirectory, withIntermediateDirectories: true
        )

        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", archiveURL.path, extractionDirectory.path]
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0,
              let package = findModelPackage(in: extractionDirectory) else {
            throw ModelInstallError.archiveInvalid
        }

        if FileManager.default.fileExists(atPath: packageURL.path) {
            try FileManager.default.removeItem(at: packageURL)
        }
        try FileManager.default.copyItem(at: package, to: packageURL)
        try? FileManager.default.removeItem(at: extractionDirectory)
        try await compileAndLoad(packageURL, compiledURL: compiledURL)
    }

    func reload() {
        model = nil
    }

    func configure(preferNeuralEngine: Bool, tileSize: Int, overlap: Int) {
        self.preferNeuralEngine = preferNeuralEngine
        self.tileSize = max(64, tileSize)
        self.overlap = max(8, overlap)
    }

    private func findModelPackage(in directory: URL) -> URL? {
        guard let enumerator = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey]
        ) else { return nil }
        for case let url as URL in enumerator where url.pathExtension == "mlpackage" {
            return url
        }
        return nil
    }

    private func compileAndLoad(_ packageURL: URL, compiledURL: URL) async throws {
        let compiled = try await MLModel.compileModel(at: packageURL)
        if FileManager.default.fileExists(atPath: compiledURL.path) {
            try FileManager.default.removeItem(at: compiledURL)
        }
        try FileManager.default.moveItem(at: compiled, to: compiledURL)
        try loadCompiledModel(at: compiledURL)
    }

    private func loadCompiledModel(at url: URL) throws {
        let config = MLModelConfiguration()
        config.computeUnits = preferNeuralEngine ? .cpuAndNeuralEngine : .cpuAndGPU
        let loaded = try MLModel(contentsOf: url, configuration: config)

        let inputs = loaded.modelDescription.inputDescriptionsByName
        let outputs = loaded.modelDescription.outputDescriptionsByName
        if let input = inputs.values.first(where: { $0.type == .image }),
           let output = outputs.values.first(where: { $0.type == .image }),
           let constraint = input.imageConstraint {
            modelInputName = input.name
            modelOutputName = output.name
            modelTile = constraint.pixelsWide
            tensorInput = false
        } else if let input = inputs.values.first(where: {
            $0.type == .multiArray && $0.multiArrayConstraint?.shape.count == 4
        }), let output = outputs.values.first(where: {
            $0.type == .multiArray && $0.multiArrayConstraint?.shape.count == 4
        }), let shape = input.multiArrayConstraint?.shape,
           shape[0].intValue == 1, shape[1].intValue == 3,
           shape[2].intValue == shape[3].intValue {
            modelInputName = input.name
            modelOutputName = output.name
            modelTile = shape[3].intValue
            tensorInput = true
        } else {
            throw ModelInstallError.incompatibleModel
        }
        model = loaded
        print("[CoreMLUpscaler] Loaded Real-ESRGAN x4plus (\(modelTile)px tiles, Neural Engine enabled: \(preferNeuralEngine))")
    }

    func upscale(
        _ image: CGImage,
        scale: Float,
        intensity: Float,
        useTiling: Bool,
        composition: CompositionSettings
    ) async -> CGImage? {
        guard model != nil else { return nil }
        let targetScale = max(1, scale)
        guard let neural = await tiledInference(
            image, useTiling: useTiling, outputScale: targetScale
        ) else { return nil }

        let base: CGImage
        if intensity < 0.999, let classical = lanczos(image, scale: targetScale) {
            base = blend(neural: neural, classical: classical, intensity: intensity) ?? neural
        } else {
            base = neural
        }
        return applyComposition(base, settings: composition) ?? base
    }

    /// In tiled mode, resize each neural tile before compositing. This avoids
    /// allocating a full 4x intermediate frame when the requested output is 1x/2x.
    private func tiledInference(
        _ image: CGImage,
        useTiling: Bool,
        outputScale: Float
    ) async -> CGImage? {
        guard model != nil else { return nil }
        let srcW = image.width
        let srcH = image.height

        if !useTiling || (srcW <= modelTile && srcH <= modelTile) {
            guard let full = inferTile(image) else { return nil }
            return abs(outputScale - Float(modelScale)) < 0.001
                ? full
                : lanczos(full, scale: outputScale / Float(modelScale))
        }

        let outW = max(1, Int((Double(srcW) * Double(outputScale)).rounded()))
        let outH = max(1, Int((Double(srcH) * Double(outputScale)).rounded()))
        guard let destCtx = makeContext(width: outW, height: outH) else { return nil }

        let tile = min(modelTile, max(64, tileSize))
        let step = max(32, tile - overlap)
        var y = 0
        while y < srcH {
            var x = 0
            while x < srcW {
                let tileW = min(tile, srcW - x)
                let tileH = min(tile, srcH - y)
                guard let cropped = image.cropping(to: CGRect(x: x, y: y, width: tileW, height: tileH)),
                      let upscaled = inferTile(cropped),
                      let valid = upscaled.cropping(to: CGRect(
                        x: 0, y: 0,
                        width: min(tileW * modelScale, upscaled.width),
                        height: min(tileH * modelScale, upscaled.height)
                      )) else {
                    return nil
                }

                let destX = Int((Double(x) * Double(outputScale)).rounded())
                let destY = Int((Double(y) * Double(outputScale)).rounded())
                let destRight = Int((Double(x + tileW) * Double(outputScale)).rounded())
                let destBottom = Int((Double(y + tileH) * Double(outputScale)).rounded())
                destCtx.interpolationQuality = .high
                destCtx.draw(valid, in: CGRect(
                    x: destX, y: destY,
                    width: max(1, destRight - destX),
                    height: max(1, destBottom - destY)
                ))
                x += step
                await Task.yield()
            }
            y += step
        }
        return destCtx.makeImage()
    }

    private func inferTile(_ tile: CGImage) -> CGImage? {
        guard let model = self.model else { return nil }
        guard let inputCG = resizeToModelInput(tile) else { return nil }
        do {
            let value: MLFeatureValue
            if tensorInput {
                guard let array = makeTensor(from: inputCG) else { return nil }
                value = MLFeatureValue(multiArray: array)
            } else {
                value = try MLFeatureValue(
                cgImage: inputCG,
                pixelsWide: modelTile,
                pixelsHigh: modelTile,
                pixelFormatType: kCVPixelFormatType_32BGRA,
                options: [:]
                )
            }
            let input = try MLDictionaryFeatureProvider(dictionary: [modelInputName: value])
            let prediction = try model.prediction(from: input)
            guard let feature = prediction.featureValue(for: modelOutputName) else { return nil }
            let rendered: CGImage
            if tensorInput {
                guard let array = feature.multiArrayValue, let image = imageFromTensor(array) else { return nil }
                rendered = image
            } else {
                guard let buffer = feature.imageBufferValue, let image = cgImage(from: buffer) else { return nil }
                rendered = image
            }
            let validWidth = min(rendered.width, tile.width * modelScale)
            let validHeight = min(rendered.height, tile.height * modelScale)
            return rendered.cropping(to: CGRect(x: 0, y: 0, width: validWidth, height: validHeight))
        } catch {
            print("[CoreMLUpscaler] inference failed: \(error.localizedDescription)")
            return nil
        }
    }

    // RGB tensors use NCHW layout and normalized floating-point values.
    private func makeTensor(from image: CGImage) -> MLMultiArray? {
        let n = modelTile
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        guard let array = try? MLMultiArray(shape: [1, 3, NSNumber(value: n), NSNumber(value: n)], dataType: .float32) else { return nil }
        let ok = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(data: bytes.baseAddress, width: n, height: n,
                bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard ok else { return nil }
        let ptr = array.dataPointer.assumingMemoryBound(to: Float.self)
        let strides = array.strides.map(\.intValue)
        for y in 0..<n {
            for x in 0..<n {
                let p = (y * n + x) * 4
                for c in 0..<3 {
                    ptr[c * strides[1] + y * strides[2] + x * strides[3]] = Float(pixels[p + c]) / 255
                }
            }
        }
        return array
    }

    private func imageFromTensor(_ array: MLMultiArray) -> CGImage? {
        let shape = array.shape.map(\.intValue)
        guard shape.count == 4, shape[0] == 1, shape[1] == 3 else { return nil }
        let h = shape[2], w = shape[3]
        guard w > 0, h > 0, w <= 8192, h <= 8192 else { return nil }
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                for c in 0..<3 {
                    let v = array[[0, NSNumber(value: c), NSNumber(value: y), NSNumber(value: x)]].floatValue
                    pixels[(y * w + x) * 4 + c] = v.isFinite ? UInt8(max(0, min(255, v * 255))) : 0
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private func resizeToModelInput(_ image: CGImage) -> CGImage? {
        guard let context = makeContext(width: modelTile, height: modelTile) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: modelTile, height: modelTile))
        return context.makeImage()
    }

    private func lanczos(_ image: CGImage, scale: Float) -> CGImage? {
        let ci = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CILanczosScaleTransform") else { return nil }
        filter.setValue(ci, forKey: kCIInputImageKey)
        filter.setValue(scale, forKey: kCIInputScaleKey)
        filter.setValue(1.0, forKey: kCIInputAspectRatioKey)
        guard let output = filter.outputImage else { return nil }
        return ciContext.createCGImage(output, from: output.extent)
    }

    private func blend(neural: CGImage, classical: CGImage, intensity: Float) -> CGImage? {
        let amount = CGFloat(max(0, min(1, intensity)))
        let neuralImage = CIImage(cgImage: neural)
        let classicalImage = CIImage(cgImage: classical)
        let extent = neuralImage.extent
        let scaledClassical = classicalImage.transformed(by: CGAffineTransform(
            scaleX: extent.width / classicalImage.extent.width,
            y: extent.height / classicalImage.extent.height
        ))
        let mixed = neuralImage.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: scaledClassical,
            kCIInputTimeKey: 1.0 - amount
        ])
        return ciContext.createCGImage(mixed, from: extent)
    }

    // Lightweight image-space adjustments; not a trained face/skin segmentation model.
    private func applyComposition(_ image: CGImage, settings: CompositionSettings) -> CGImage? {
        let extent = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var result = CIImage(cgImage: image)
        func unit(_ v: Double) -> Double { max(0, min(1, v)) }
        for _ in 0..<max(1, min(4, settings.passes)) {
            result = result.applyingFilter("CINoiseReduction", parameters: [
                "inputNoiseLevel": 0.02 * unit(settings.tone) * (1 - 0.7 * unit(settings.grainPreservation)),
                "inputSharpness": 0.4
            ]).cropped(to: extent)
        }
        let detail = unit(settings.structure) * (1 - 0.5 * unit(settings.skinProtection))
            + 0.25 * unit(settings.skinStructure)
        result = result.applyingFilter("CIUnsharpMask", parameters: [
            kCIInputRadiusKey: 1 + 3 * unit(settings.feather),
            kCIInputIntensityKey: detail
        ]).cropped(to: extent)
        result = result.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: 1 + 0.15 * unit(settings.colour),
            kCIInputContrastKey: 1 + 0.08 * unit(settings.tone) * (1 - unit(settings.tonePreservation))
        ]).cropped(to: extent)
        return ciContext.createCGImage(result, from: extent)
    }

    private func makeContext(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    private func cgImage(from buffer: CVPixelBuffer) -> CGImage? {
        let image = CIImage(cvPixelBuffer: buffer)
        return ciContext.createCGImage(image, from: image.extent)
    }
}

private enum ModelInstallError: LocalizedError {
    case downloadFailed(String)
    case checksumMismatch
    case archiveInvalid
    case incompatibleModel

    var errorDescription: String? {
        switch self {
        case .downloadFailed(let message): return "Could not download the Real-ESRGAN model. \(message)"
        case .checksumMismatch: return "The downloaded model failed its SHA-256 integrity check. Please retry."
        case .archiveInvalid: return "The downloaded model archive is invalid or does not contain a Core ML package."
        case .incompatibleModel: return "The downloaded Core ML model does not expose compatible image input and output features."
        }
    }
}
