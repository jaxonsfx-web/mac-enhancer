import AppKit
import CoreImage
import CoreVideo
import CoreGraphics
import DLSSCore
import DLSSMLX
import DLSSMedia
import Metal

/// Immutable UI snapshot safe to pass into the MLX processing actor.
struct MLXEnhancementOptions: Sendable {
    let style: NRStyle
    let intensity: Float
    let localTone: Float
    let localStructure: Float
    let skinStructure: Float
    let automaticMask: Bool
    let detailStrength: Float
    let colourStrength: Float
    let performancePreset: PerformancePreset

    @MainActor
    init(settings: EnhancementSettings) {
        style = settings.nrStyle
        intensity = min(2, max(0, settings.effectiveIntensity))
        localTone = min(1, max(0, Float(settings.localToneStrength)))
        localStructure = min(1, max(0, Float(settings.localStructureStrength)))
        skinStructure = min(1, max(0, Float(settings.skinStructureStrength)))
        automaticMask = settings.automaticMask
        detailStrength = min(2, max(0, Float(settings.localStructureStrength)))
        colourStrength = min(2, max(0, Float(settings.nrColorStrength)))
        performancePreset = settings.performancePreset
    }

    var featureControls: NeuralRenderingFeatureControls {
        let styleIndex: Float
        switch style {
        case .default: styleIndex = 0
        case .natural: styleIndex = 1
        case .cinematic: styleIndex = 2
        }
        let mask = automaticMask
            ? NeuralRenderingAutomaticMaskConfiguration(
                skinStructureStrength: skinStructure,
                automaticMaskStructureStrength: localStructure
              )
            : nil
        return NeuralRenderingFeatureControls(
            normalizedStyle: styleIndex / 128,
            localToneStrength: localTone,
            localStructureStrength: localStructure,
            automaticMask: mask
        )
    }
}

/// The actual upstream MLX transformer + temporal frame history. There is no
/// Core ML/Lanczos fallback masquerading as neural enhancement.
actor MLXEnhancementProcessor {
    private var renderer: MLXNeuralRenderingDeviceTemporalBackend?
    private var opticalFlow: NativeOpticalFlow?
    private var outputWriter: MLXPixelBufferWriter?
    private var loadedModelURL: URL?
    private var loadedPreset: PerformancePreset?
    private var frameWidth = 0
    private var frameHeight = 0
    private var frameIndex: UInt64 = 0
    private var streamID: UInt64 = 1
    private var lastTimestamp: Double?
    private let ciContext: CIContext

    init() {
        if let device = MTLCreateSystemDefaultDevice() {
            ciContext = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
        } else {
            ciContext = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])
        }
    }

    func isModelAvailable() -> Bool { Self.findModel() != nil }

    func loadModel(for preset: PerformancePreset) throws {
        guard let url = Self.findModel() else {
            renderer = nil
            loadedModelURL = nil
            throw MLXMediaError("NR.dlss was not found. Run scripts/prepare-dlss-model.sh with your legally obtained nvngx_dlssnr.dll, then put NR.dlss in Models/ or Application Support/NeuralEnhancer/Models/.")
        }
        if loadedModelURL == url, loadedPreset == preset, renderer != nil { return }
        let mode: MLXExecutionMode
        let precision: MLXComputePrecision
        switch preset {
        case .quality:
            mode = .eager
            precision = .float32
        case .balanced:
            mode = .metalFused
            precision = .float16
        case .performance:
            mode = .int8Fast
            precision = .float16
        }
        renderer = try MLXNeuralRenderingDeviceTemporalBackend(
            packageURL: url,
            executionMode: mode,
            computePrecision: precision
        )
        loadedModelURL = url
        loadedPreset = preset
        resetSequence()
    }

    func resetSequence() {
        opticalFlow = nil
        outputWriter = nil
        frameWidth = 0
        frameHeight = 0
        frameIndex = 0
        lastTimestamp = nil
        streamID &+= 1
    }

    func process(_ image: CGImage, timestamp: Double, options: MLXEnhancementOptions,
                 temporal: Bool) async throws -> CGImage {
        if renderer == nil || loadedModelURL != Self.findModel() || loadedPreset != options.performancePreset { try loadModel(for: options.performancePreset) }
        guard let renderer else { throw MLXMediaError("The MLX neural renderer is not loaded.") }
        try Task.checkCancellation()

        let width = image.width
        let height = image.height
        guard width >= 2, height >= 2 else { throw MLXMediaError("Image dimensions are too small.") }

        if let previous = lastTimestamp, temporal, timestamp - previous > 0.5 {
            await renderer.reset(sequenceID: streamID)
            // NativeOpticalFlow in the pinned DLSSMedia revision has no reset()
            // API; create a fresh estimator to clear its temporal history.
            opticalFlow = temporal
                ? try NativeOpticalFlow(width: width, height: height, mode: .automatic)
                : nil
            frameIndex = 0
            streamID &+= 1
        }
        if width != frameWidth || height != frameHeight {
            opticalFlow = nil
            outputWriter = nil
            frameWidth = width
            frameHeight = height
            frameIndex = 0
            streamID &+= 1
            outputWriter = try MLXPixelBufferWriter(width: width, height: height, halfOutput: true)
            if temporal {
                opticalFlow = try NativeOpticalFlow(width: width, height: height, mode: .automatic)
            }
        }
        lastTimestamp = timestamp

        let inputBuffer = try Self.makePixelBuffer(from: image)
        let input = try MLXVideoFrame(pixelBuffer: MLXPixelBuffer(inputBuffer))
        let motion: MLXVideoMotion?
        if temporal, let opticalFlow {
            motion = try await opticalFlow.prepare(input, index: Int(frameIndex), sceneCutThreshold: 0.30)
        } else {
            motion = nil
        }
        let outputOptions = try MLXVideoOutputOptions(
            width: width,
            height: height,
            detailStrength: options.detailStrength,
            colourStrength: options.colourStrength
        )
        let result = try await renderer.renderVideoFrame(
            input,
            motion: motion,
            context: NeuralRenderFrameContext(streamID: streamID, frameIndex: frameIndex),
            processingScale: 1,
            temporal: temporal,
            outputOptions: outputOptions,
            featureControls: options.featureControls,
            intensity: options.intensity
        )
        frameIndex &+= 1
        try Task.checkCancellation()

        guard let outputWriter else { throw MLXMediaError("MLX output surface is unavailable.") }
        let output = try await outputWriter.write(result)
        let ciImage = CIImage(cvPixelBuffer: output.buffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
            throw MLXMediaError("Could not convert the MLX output into a display image.")
        }
        return cgImage
    }

    private static func findModel() -> URL? {
        var candidates: [URL] = []
        if let bundled = Bundle.main.resourceURL {
            candidates.append(bundled.appendingPathComponent("Models/NR.dlss", isDirectory: true))
            candidates.append(bundled.appendingPathComponent("NR.dlss", isDirectory: true))
        }
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(support.appendingPathComponent("NeuralEnhancer/Models/NR.dlss", isDirectory: true))
        }
        return candidates.first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("manifest.json").path)
        }
    }

    private static func makePixelBuffer(from image: CGImage) throws -> CVPixelBuffer {
        var pixelBuffer: CVPixelBuffer?
        let attributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: image.width,
            kCVPixelBufferHeightKey: image.height,
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, image.width, image.height,
            kCVPixelFormatType_32BGRA, attributes as CFDictionary, &pixelBuffer
        )
        guard status == kCVReturnSuccess, let pixelBuffer else {
            throw MLXMediaError("Could not allocate an IOSurface-backed input frame (\(status)).")
        }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer),
              let context = CGContext(
                data: base,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
              ) else {
            throw MLXMediaError("Could not create the input pixel buffer context.")
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return pixelBuffer
    }
}
