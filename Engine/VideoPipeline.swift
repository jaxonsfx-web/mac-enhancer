import AVFoundation
import CoreImage
import AppKit

final class VideoPipeline {

    var sourceURL: URL?
    private let context = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])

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

    /// Progressive frame-by-frame export. Designed for 16 GB Air – one frame in flight.
    func processVideo(
        settings: EnhancementSettings,
        enhance: @escaping (CGImage, EnhancementSettings) async -> CGImage?,
        progress: @escaping (Double, String) -> Void
    ) async -> URL? {

        guard let sourceURL else { return nil }

        let asset = AVURLAsset(url: sourceURL)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first else { return nil }

        let duration = try? await asset.load(.duration)
        let fps = try? await track.load(.nominalFrameRate)
        let size = try? await track.load(.naturalSize)
        guard let duration, let fps, fps > 0, let size else { return nil }

        let total = max(1, Int(CMTimeGetSeconds(duration) * Double(fps)))
        progress(0, "Preparing writer…")

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("NeuralEnhanced_\(UUID().uuidString).mp4")

        guard let writer = try? AVAssetWriter(outputURL: outURL, fileType: .mp4) else { return nil }

        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height)
        ])
        writerInput.expectsMediaDataInRealTime = false

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
            ]
        )
        writer.add(writerInput)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        guard let reader = try? AVAssetReader(asset: asset) else { return nil }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ])
        reader.add(output)
        reader.startReading()

        var idx = 0
        while reader.status == .reading {
            guard let sample = output.copyNextSampleBuffer(),
                  let pb = CMSampleBufferGetImageBuffer(sample) else { break }

            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            let ci = CIImage(cvPixelBuffer: pb)

            if let cg = context.createCGImage(ci, from: ci.extent),
               let enhanced = await enhance(cg, settings),
               let outPB = makePixelBuffer(from: enhanced, prototype: pb) {

                while !writerInput.isReadyForMoreMediaData {
                    try? await Task.sleep(nanoseconds: 4_000_000)
                }
                adaptor.append(outPB, withPresentationTime: pts)
            }

            idx += 1
            progress(Double(idx) / Double(total), "Frame \(idx)/\(total)")
            // Thermal relief on fanless Air
            if idx % 8 == 0 {
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
        }

        writerInput.markAsFinished()
        await writer.finishWriting()

        if writer.status == .completed {
            progress(1, "Video export complete")
            return outURL
        }
        return nil
    }

    private func makePixelBuffer(from image: CGImage, prototype: CVPixelBuffer) -> CVPixelBuffer? {
        var out: CVPixelBuffer?
        let w = CVPixelBufferGetWidth(prototype)
        let h = CVPixelBufferGetHeight(prototype)
        CVPixelBufferCreate(
            kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA,
            [
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true
            ] as CFDictionary, &out
        )
        guard let buffer = out else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        if let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) {
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return buffer
    }
}
