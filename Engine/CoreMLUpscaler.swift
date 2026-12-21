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

        guard let input = loaded.modelDescription.inputDescriptionsByName.values.first(where: {
            $0.type == .image && $0.imageConstraint != nil
        }), let output = loaded.modelDescription.outputDescriptionsByName.values.first(where: {
            $0.type == .image
        }), let inputConstraint = input.imageConstraint else {
            throw ModelInstallError.incompatibleModel
        }

        modelInputName = input.name
        modelOutputName = output.name
        modelTile = inputConstraint.pixelsWide
        model = loaded
        print("[CoreMLUpscaler] Loaded Real-ESRGAN x4plus (\(modelTile)px tiles, Neural Engine enabled: \(preferNeuralEngine))")
    }

    func upscale(
        _ image: CGImage,
        scale: Float,
        intensity: Float,
        useTiling: Bool
    ) async -> CGImage? {
        guard model != nil else { return nil }
        let targetScale = max(1, scale)
        guard let neural = await tiledInference(
            image, useTiling: useTiling, outputScale: targetScale
        ) else { return nil }

        guard intensity < 0.999 else { return neural }
        guard let classical = lanczos(image, scale: targetScale) else { return neural }
        return blend(neural: neural, classical: classical, intensity: intensity) ?? neural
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
            guard let full = await inferTile(image) else { return nil }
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
                      let upscaled = await inferTile(cropped),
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

    private func inferTile(_ tile: CGImage) async -> CGImage? {
        guard let model = self.model else { return nil }
        guard let inputCG = resizeToModelInput(tile) else { return nil }
        do {
            let value = try MLFeatureValue(
                cgImage: inputCG,
                pixelsWide: modelTile,
                pixelsHigh: modelTile,
                pixelFormatType: kCVPixelFormatType_32BGRA,
                options: [:]
            )
            let input = try MLDictionaryFeatureProvider(dictionary: [modelInputName: value])
            let prediction = try await model.prediction(from: input)
            guard let buffer = prediction.featureValue(for: modelOutputName)?.imageBufferValue else {
                return nil
            }
            guard let rendered = cgImage(from: buffer) else { return nil }
            let validWidth = min(rendered.width, tile.width * modelScale)
            let validHeight = min(rendered.height, tile.height * modelScale)
            return rendered.cropping(to: CGRect(x: 0, y: 0, width: validWidth, height: validHeight))
        } catch {
            print("[CoreMLUpscaler] inference failed: \(error.localizedDescription)")
            return nil
        }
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
