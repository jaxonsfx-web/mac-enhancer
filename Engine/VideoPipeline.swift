import AVFoundation
import CoreImage
import AppKit
import CoreGraphics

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

        let asset = AVURLAsset(url: sourceURL)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first else {
            await progress(0, "No video track")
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

        await progress(0.02, "Preparing \(outW)×\(outH) @ \(String(format: "%.1f", fps))fps…")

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
                    frameIndex += 1
                    continue
                }

                let finalCG: CGImage
                if enhanced.width != outW || enhanced.height != outH {
                    finalCG = resize(enhanced, width: outW, height: outH) ?? enhanced
                } else {
                    finalCG = enhanced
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
            await progress(p, "Video frame \(frameIndex)/\(total)")

            if frameIndex % 4 == 0 {
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
        }

        writerInput.markAsFinished()
        await writer.finishWriting()

        if !ok || writer.status == .failed {
            await progress(1, "Video export failed")
            try? FileManager.default.removeItem(at: outURL)
            return nil
        }

        if let muxed = await muxAudio(video: outURL, source: sourceURL) {
            await progress(1, "Video export complete")
            return muxed
        }

        await progress(1, "Video export complete")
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
