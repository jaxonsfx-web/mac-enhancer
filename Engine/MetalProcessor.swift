import Metal
import MetalKit
import CoreGraphics
import AppKit
import CoreImage

/// Classical enhancement path. Every UI slider maps into EnhanceParams.
final class MetalProcessor {

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private var pipeline: MTLComputePipelineState?
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])

    init() {
        guard let dev = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal is required on this Mac")
        }
        device = dev
        queue = device.makeCommandQueue()!

        if let lib = device.makeDefaultLibrary(),
           let fn = lib.makeFunction(name: "enhanceKernel") {
            do {
                pipeline = try device.makeComputePipelineState(function: fn)
            } catch {
                print("[MetalProcessor] pipeline error: \(error)")
            }
        } else {
            print("[MetalProcessor] enhanceKernel not found — Core Image fallback active")
        }
    }

    func enhance(image: CGImage, mask: CGImage, settings: EnhancementSettings) -> CGImage? {
        if let pipeline,
           let result = metalPass(image: image, mask: mask, settings: settings, pipeline: pipeline) {
            return result
        }
        return coreImagePass(image: image, settings: settings)
    }

    private func metalPass(
        image: CGImage,
        mask: CGImage,
        settings: EnhancementSettings,
        pipeline: MTLComputePipelineState
    ) -> CGImage? {
        let w = image.width
        let h = image.height

        guard let inTex  = makeTexture(from: image, usage: [.shaderRead]),
              let maskTex = makeTexture(from: mask, usage: [.shaderRead]),
              let outTex = makeEmptyTexture(width: w, height: h) else { return nil }

        var params = EnhanceParams(
            intensity: settings.effectiveIntensity,
            localTone: Float(settings.localToneStrength),
            localStructure: Float(settings.localStructureStrength),
            skinStrength: Float(settings.skinStructureStrength),
            colorStrength: Float(settings.nrColorStrength),
            tonePreserve: Float(settings.tonePreservation),
            grainPreserve: Float(settings.grainPreservation),
            faceProtect: Float(settings.faceSkinProtection),
            feather: settings.effectiveMaskFeather
        )

        guard let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeComputeCommandEncoder() else { return nil }

        enc.setComputePipelineState(pipeline)
        enc.setTexture(inTex, index: 0)
        enc.setTexture(maskTex, index: 1)
        enc.setTexture(outTex, index: 2)
        enc.setBytes(&params, length: MemoryLayout<EnhanceParams>.stride, index: 0)

        let tw = pipeline.threadExecutionWidth
        let th = max(1, pipeline.maxTotalThreadsPerThreadgroup / tw)
        let tptg = MTLSize(width: tw, height: th, depth: 1)
        let groups = MTLSize(
            width: (w + tw - 1) / tw,
            height: (h + th - 1) / th,
            depth: 1
        )
        enc.dispatchThreadgroups(groups, threadsPerThreadgroup: tptg)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        return makeCGImage(from: outTex)
    }

    private func coreImagePass(image: CGImage, settings: EnhancementSettings) -> CGImage? {
        var ci = CIImage(cgImage: image)
        let intensity = CGFloat(settings.effectiveIntensity)

        if settings.localStructureStrength > 0.01 {
            let radius = 1.2 + settings.localStructureStrength * 2.0
            let amount = settings.localStructureStrength * intensity * 1.1
            if let f = CIFilter(name: "CIUnsharpMask") {
                f.setValue(ci, forKey: kCIInputImageKey)
                f.setValue(radius, forKey: kCIInputRadiusKey)
                f.setValue(amount, forKey: kCIInputIntensityKey)
                if let o = f.outputImage { ci = o }
            }
        }

        if settings.localToneStrength > 0.01 || settings.nrColorStrength > 0.01 {
            if let f = CIFilter(name: "CIColorControls") {
                f.setValue(ci, forKey: kCIInputImageKey)
                f.setValue(1.0 + settings.localToneStrength * intensity * 0.30, forKey: kCIInputContrastKey)
                f.setValue(1.0 + settings.nrColorStrength * 0.18, forKey: kCIInputSaturationKey)
                if let o = f.outputImage { ci = o }
            }
        }

        if settings.tonePreservation > 0.01 {
            let original = CIImage(cgImage: image)
            let t = settings.tonePreservation * (1.0 - intensity * 0.5)
            ci = ci.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: original,
                kCIInputTimeKey: t
            ])
        }

        return ciContext.createCGImage(ci, from: ci.extent)
    }

    private func makeTexture(from image: CGImage, usage: MTLTextureUsage) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: image.width,
            height: image.height,
            mipmapped: false
        )
        desc.usage = usage
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }

        let bpr = image.width * 4
        guard let ctx = CGContext(
            data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: bpr,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        if let data = ctx.data {
            tex.replace(region: MTLRegionMake2D(0, 0, image.width, image.height),
                        mipmapLevel: 0, withBytes: data, bytesPerRow: bpr)
        }
        return tex
    }

    private func makeEmptyTexture(width: Int, height: Int) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        desc.usage = [.shaderWrite, .shaderRead]
        return device.makeTexture(descriptor: desc)
    }

    private func makeCGImage(from texture: MTLTexture) -> CGImage? {
        let w = texture.width
        let h = texture.height
        let bpr = w * 4
        var bytes = [UInt8](repeating: 0, count: bpr * h)
        texture.getBytes(&bytes, bytesPerRow: bpr,
                         from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)

        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: bpr, space: cs, bitmapInfo: CGBitmapInfo(rawValue: info),
                               provider: provider, decode: nil, shouldInterpolate: false,
                               intent: .defaultIntent) else { return nil }
        return cg
    }
}

/// Must match Enhancement.metal struct layout exactly (all Float32).
struct EnhanceParams {
    var intensity: Float
    var localTone: Float
    var localStructure: Float
    var skinStrength: Float
    var colorStrength: Float
    var tonePreserve: Float
    var grainPreserve: Float
    var faceProtect: Float
    var feather: Float
}
