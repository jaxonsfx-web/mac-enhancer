import AVFoundation
import CoreImage
import AppKit
import CoreGraphics
import Vision
import CoreVideo

/// Frame-by-frame video enhance for MacBook Air.
@MainActor
final class VideoPipeline {

    var sourceURL: URL?

    func firstFrame(from url: URL) async -> NSImage? {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 1920, height: 1080)
        do {
            let (cg, _) = try await gen.image(at: .zero)
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        } catch {
            print("[VideoPipeline] firstFrame: \(error)")
            return nil
        }
    }

    func processVideo(
        scale: Float,
        maxFrames: Int? = nil,
        enhance: @escaping @MainActor (CGImage, Double) async -> CGImage?,
        progress: @escaping @MainActor (Double, String) -> Void
    ) async -> URL? {

        guard let sourceURL else { return nil }

        // Temporal history is scoped to this export and cannot leak between clips.
        let temporalStabilizer = TemporalStabilizer()

        let asset = AVURLAsset(url: sourceURL)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first else {
            progress(0, "No video track")
            return nil
        }

        let duration = (try? await asset.load(.duration)) ?? .zero
        let fps = (try? await track.load(.nominalFrameRate)).flatMap { $0 > 0 ? $0 : nil } ?? 30
        let natural = (try? await track.load(.naturalSize)) ?? .zero
        let transform = (try? await track.load(.preferredTransform)) ?? .identity
        let display = natural.applying(transform)
        let srcW = abs(Int(display.width))
        let srcH = abs(Int(display.height))
        guard srcW > 1, srcH > 1 else { return nil }

        let outW = max(2, (Int(Float(srcW) * scale) / 2) * 2)
        let outH = max(2, (Int(Float(srcH) * scale) / 2) * 2)

        let seconds = CMTimeGetSeconds(duration)
        let estimated = max(1, Int(seconds * Double(fps)))
        let total = maxFrames.map { min(estimated, $0) } ?? estimated

        progress(0.02, "Preparing \(outW)×\(outH) @ \(String(format: "%.1f", fps))fps…")

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("NeuralEnhanced_\(UUID().uuidString).mp4")

        guard let writer = try? AVAssetWriter(outputURL: outURL, fileType: .mp4) else { return nil }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: outW,
            AVVideoHeightKey: outH,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: outW * outH * 6,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ]
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        writerInput.expectsMediaDataInRealTime = false

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: outW,
                kCVPixelBufferHeightKey as String: outH
            ]
        )
        guard writer.canAdd(writerInput) else { return nil }
        writer.add(writerInput)

        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        gen.maximumSize = CGSize(width: srcW, height: srcH)

        let frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, Int32(fps.rounded()))))
        var frameIndex = 0
        var ok = true

        while frameIndex < total {
            if Task.isCancelled { ok = false; break }

            let t = CMTimeMultiply(frameDuration, multiplier: Int32(frameIndex))
            if CMTimeCompare(t, duration) >= 0 { break }

            do {
                let (cg, _) = try await gen.image(at: t)
                guard let enhanced = await enhance(cg, t.seconds) else {
                    temporalStabilizer.reset()
                    frameIndex += 1
                    continue
                }

                // Reuse a small amount of the previous enhanced frame only when
                // optical flow is valid and the source frames do not indicate a cut.
                let stableEnhanced = temporalStabilizer.process(
                    source: cg,
                    enhanced: enhanced
                )

                let finalCG: CGImage
                if stableEnhanced.width != outW || stableEnhanced.height != outH {
                    finalCG = resize(stableEnhanced, width: outW, height: outH) ?? stableEnhanced
                } else {
                    finalCG = stableEnhanced
                }

                guard let pb = pixelBuffer(from: finalCG, width: outW, height: outH) else {
                    frameIndex += 1
                    continue
                }

                while !writerInput.isReadyForMoreMediaData {
                    try await Task.sleep(nanoseconds: 2_000_000)
                    if Task.isCancelled { ok = false; break }
                }
                if !ok { break }

                let pts = CMTimeMultiply(frameDuration, multiplier: Int32(frameIndex))
                adaptor.append(pb, withPresentationTime: pts)
            } catch {
                print("[VideoPipeline] frame \(frameIndex): \(error)")
            }

            frameIndex += 1
            let p = 0.05 + 0.90 * Double(frameIndex) / Double(total)
            progress(p, "Video frame \(frameIndex)/\(total)")

            if frameIndex % 4 == 0 {
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
        }

        writerInput.markAsFinished()
        await writer.finishWriting()
        temporalStabilizer.reset()

        if !ok || writer.status == .failed {
            progress(1, "Video export failed")
            try? FileManager.default.removeItem(at: outURL)
            return nil
        }

        if let muxed = await muxAudio(video: outURL, source: sourceURL) {
            progress(1, "Video export complete")
            return muxed
        }

        progress(1, "Video export complete")
        return outURL
    }

    private func muxAudio(video: URL, source: URL) async -> URL? {
        let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let ffmpeg else { return nil }

        let out = FileManager.default.temporaryDirectory
            .appendingPathComponent("NeuralEnhanced_audio_\(UUID().uuidString).mp4")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: ffmpeg)
        proc.arguments = [
            "-y", "-hide_banner", "-loglevel", "error",
            "-i", video.path,
            "-i", source.path,
            "-map", "0:v:0", "-map", "1:a:0?",
            "-c:v", "copy", "-c:a", "aac", "-b:a", "192k",
            "-shortest",
            out.path
        ]
        do {
            try proc.run()
            proc.waitUntilExit()
            if proc.terminationStatus == 0, FileManager.default.fileExists(atPath: out.path) {
                try? FileManager.default.removeItem(at: video)
                return out
            }
        } catch {
            print("[VideoPipeline] ffmpeg mux: \(error)")
        }
        return nil
    }

    private func resize(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    private func pixelBuffer(from image: CGImage, width: Int, height: Int) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height,
            kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb
        )
        guard status == kCVReturnSuccess, let pb else { return nil }

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }

        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pb),
            width: width, height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pb
    }
}


/// Conservative temporal blending for video exports.
///
/// Vision optical flow is used as a motion gate. This first pass deliberately
/// avoids warping: it blends only a small amount of history when motion is low,
/// and clears history on scene cuts, size changes, or flow failures.
private final class TemporalStabilizer {
    private var previousSource: CGImage?
    private var previousEnhanced: CGImage?

    private let context = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false
    ])

    private let flowMaximumDimension = 512
    private let signatureWidth = 80
    private let signatureHeight = 45

    func reset() {
        previousSource = nil
        previousEnhanced = nil
    }

    func process(source: CGImage, enhanced: CGImage) -> CGImage {
        guard let oldSource = previousSource,
              let oldEnhanced = previousEnhanced else {
            remember(source: source, enhanced: enhanced)
            return enhanced
        }

        guard oldSource.width == source.width,
              oldSource.height == source.height,
              oldEnhanced.width == enhanced.width,
              oldEnhanced.height == enhanced.height else {
            remember(source: source, enhanced: enhanced)
            return enhanced
        }

        guard let oldFlow = makeFlowImage(oldSource),
              let newFlow = makeFlowImage(source),
              let flowMagnitude = estimateMedianFlow(
                previous: oldFlow,
                current: newFlow
              ),
              let oldSignature = makeLumaSignature(oldSource),
              let newSignature = makeLumaSignature(source) else {
            // A failed flow request is not safe to blend across.
            remember(source: source, enhanced: enhanced)
            return enhanced
        }

        let frameDifference = meanDifference(oldSignature, newSignature)

        // Abrupt luminance/content changes are treated as scene cuts.
        if frameDifference > 0.22 {
            remember(source: source, enhanced: enhanced)
            return enhanced
        }

        // Vision flow vectors are interpreted conservatively across SDK
        // revisions: values above 2 are treated as pixel-space vectors;
        // smaller values are treated as normalized displacement.
        let normalizedMotion: Double
        if flowMagnitude > 2.0 {
            normalizedMotion = flowMagnitude /
                hypot(Double(newFlow.width), Double(newFlow.height))
        } else {
            normalizedMotion = flowMagnitude
        }

        // Fade history out quickly when there is camera/object movement.
        let motionConfidence = max(0.0, min(1.0, 1.0 - normalizedMotion / 0.025))
        let cutConfidence = max(0.0, min(1.0, 1.0 - frameDifference / 0.14))
        let previousWeight = 0.10 * motionConfidence * cutConfidence

        let output: CGImage
        if previousWeight > 0.005,
           let blended = blend(
                current: enhanced,
                previous: oldEnhanced,
                previousWeight: previousWeight
           ) {
            output = blended
        } else {
            output = enhanced
        }

        // Keep the unblended current frame to prevent recursive ghost trails.
        remember(source: source, enhanced: enhanced)
        return output
    }

    private func remember(source: CGImage, enhanced: CGImage) {
        previousSource = source
        previousEnhanced = enhanced
    }

    private func makeFlowImage(_ image: CGImage) -> CGImage? {
        let scale = min(
            1.0,
            Double(flowMaximumDimension) / Double(max(image.width, image.height))
        )
        let width = max(64, Int((Double(image.width) * scale).rounded()))
        let height = max(64, Int((Double(image.height) * scale).rounded()))

        guard let bitmap = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        bitmap.interpolationQuality = .low
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bitmap.makeImage()
    }

    private func estimateMedianFlow(previous: CGImage, current: CGImage) -> Double? {
        guard previous.width == current.width,
              previous.height == current.height else {
            return nil
        }

        let request = VNGenerateOpticalFlowRequest(
            targetedCGImage: current,
            options: [:]
        )
        request.computationAccuracy = .low
        request.outputPixelFormat = kCVPixelFormatType_TwoComponent32Float

        let handler = VNImageRequestHandler(cgImage: previous, options: [:])

        do {
            try handler.perform([request])
        } catch {
            print("[TemporalStabilizer] Optical flow failed: \\(error)")
            return nil
        }

        guard let buffer = request.results?.first?.pixelBuffer,
              CVPixelBufferGetPixelFormatType(buffer) ==
                kCVPixelFormatType_TwoComponent32Float else {
            return nil
        }

        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddress(buffer) else {
            return nil
        }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rowFloats = CVPixelBufferGetBytesPerRow(buffer) / MemoryLayout<Float>.size
        guard width > 0, height > 0, rowFloats >= width * 2 else {
            return nil
        }

        let values = base.assumingMemoryBound(to: Float.self)
        var magnitudes: [Double] = []
        let columns = 10
        let rows = 6

        for row in 0..<rows {
            for column in 0..<columns {
                let x = min(width - 1, ((column * 2 + 1) * width) / (columns * 2))
                let y = min(height - 1, ((row * 2 + 1) * height) / (rows * 2))
                let index = y * rowFloats + x * 2
                let dx = Double(values[index])
                let dy = Double(values[index + 1])
                if dx.isFinite && dy.isFinite {
                    magnitudes.append(hypot(dx, dy))
                }
            }
        }

        guard !magnitudes.isEmpty else { return nil }
        magnitudes.sort()
        return magnitudes[magnitudes.count / 2]
    }

    private func makeLumaSignature(_ image: CGImage) -> [UInt8]? {
        guard let bitmap = CGContext(
            data: nil,
            width: signatureWidth,
            height: signatureHeight,
            bitsPerComponent: 8,
            bytesPerRow: signatureWidth,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }

        bitmap.interpolationQuality = .low
        bitmap.draw(
            image,
            in: CGRect(x: 0, y: 0, width: signatureWidth, height: signatureHeight)
        )

        guard let data = bitmap.data else { return nil }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        return Array(
            UnsafeBufferPointer(
                start: bytes,
                count: signatureWidth * signatureHeight
            )
        )
    }

    private func meanDifference(_ first: [UInt8], _ second: [UInt8]) -> Double {
        guard first.count == second.count, !first.isEmpty else { return 1.0 }
        var sum = 0.0
        for index in first.indices {
            sum += abs(Double(first[index]) - Double(second[index]))
        }
        return sum / Double(first.count) / 255.0
    }

    private func blend(
        current: CGImage,
        previous: CGImage,
        previousWeight: Double
    ) -> CGImage? {
        guard current.width == previous.width,
              current.height == previous.height else {
            return nil
        }

        let currentImage = CIImage(cgImage: current)
        let previousImage = CIImage(cgImage: previous)
        let transition = currentImage.applyingFilter(
            "CIDissolveTransition",
            parameters: [
                kCIInputTargetImageKey: previousImage,
                kCIInputTimeKey: max(0.0, min(0.10, previousWeight))
            ]
        )

        return context.createCGImage(transition, from: currentImage.extent)
    }
}
