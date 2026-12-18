import CoreImage
import Metal
import MetalKit

enum Backdrop {
    static func texture(from url: URL, device: MTLDevice, side: CGFloat = 256) -> MTLTexture? {
        guard let image = CIImage(contentsOf: url) else { return nil }
        let scale = side / max(image.extent.width, image.extent.height)
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let extent = small.extent.integral
        let blurred = small
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: side * 0.14])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.15])
            .cropped(to: extent)
        let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        guard let rendered = context.createCGImage(blurred, from: extent) else { return nil }
        return try? MTKTextureLoader(device: device).newTexture(cgImage: rendered, options: [
            .SRGB: false,
            .origin: MTKTextureLoader.Origin.topLeft,
            .textureUsage: MTLTextureUsage.shaderRead.rawValue,
            .textureStorageMode: MTLStorageMode.private.rawValue,
        ])
    }
}
