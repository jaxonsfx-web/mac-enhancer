import Vision
import CoreImage
import CoreGraphics
import AppKit

final class MaskGenerator {

    private let context = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])

    func makeMask(
        from image: CGImage,
        automatic: Bool,
        custom: URL?,
        feather: Float
    ) async -> CGImage {

        if let custom,
           let ns = NSImage(contentsOf: custom),
           let cg = ns.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return resizeMask(cg, to: CGSize(width: image.width, height: image.height), feather: feather)
        }

        guard automatic else {
            return solid(width: image.width, height: image.height, value: 1.0)
        }

        return await faceProtectionMask(from: image, feather: feather)
    }

    private func faceProtectionMask(from image: CGImage, feather: Float) async -> CGImage {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return solid(width: image.width, height: image.height, value: 0.85)
        }

        let faces = request.results ?? []
        let w = image.width
        let h = image.height

        guard let ctx = CGContext(
            data: nil, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return solid(width: w, height: h, value: 0.85)
        }

        // High value = full enhancement
        ctx.setFillColor(gray: 0.92, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        for face in faces {
            let b = face.boundingBox
            let rect = CGRect(
                x: b.origin.x * CGFloat(w),
                y: (1 - b.origin.y - b.height) * CGFloat(h),
                width: b.width * CGFloat(w),
                height: b.height * CGFloat(h)
            )
            let expanded = rect.insetBy(dx: -rect.width * 0.18, dy: -rect.height * 0.28)
            ctx.setFillColor(gray: 0.12, alpha: 1)
            ctx.fillEllipse(in: expanded)
        }

        guard let raw = ctx.makeImage() else {
            return solid(width: w, height: h, value: 0.85)
        }

        if feather > 0.04 {
            let ci = CIImage(cgImage: raw)
            let blurred = ci.applyingFilter("CIGaussianBlur", parameters: [
                kCIInputRadiusKey: feather * 14
            ])
            if let out = context.createCGImage(blurred, from: CGRect(x: 0, y: 0, width: w, height: h)) {
                return out
            }
        }
        return raw
    }

    private func solid(width: Int, height: Int, value: CGFloat) -> CGImage {
        let ci = CIImage(color: CIColor(red: value, green: value, blue: value))
            .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
        return context.createCGImage(ci, from: ci.extent)!
    }

    private func resizeMask(_ mask: CGImage, to size: CGSize, feather: Float) -> CGImage {
        let ci = CIImage(cgImage: mask)
        let sx = size.width / CGFloat(mask.width)
        let sy = size.height / CGFloat(mask.height)
        var result = ci.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        if feather > 0.04 {
            result = result.applyingFilter("CIGaussianBlur", parameters: [
                kCIInputRadiusKey: feather * 10
            ])
        }
        return context.createCGImage(result, from: CGRect(origin: .zero, size: size)) ?? mask
    }
}
