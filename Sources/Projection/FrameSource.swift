import SwiftUI
import CoreVideo

/// 把 SwiftUI 仪表视图渲染为编码器输入帧（iOS 16+ ImageRenderer）。
/// 投屏输出按 5 寸横屏规格渲染（B4 对齐后锁定 800×480 或实测值）。
@MainActor
final class FrameSource {
    private var pixelPool: CVPixelBufferPool?

    func makeBuffer<V: View>(from view: V, size: CGSize) -> CVPixelBuffer? {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 1
        guard let cgImage = renderer.uiImage?.cgImage else { return nil }
        return buffer(from: cgImage)
    }

    private func buffer(from cgImage: CGImage) -> CVPixelBuffer? {
        let w = cgImage.width, h = cgImage.height
        if pixelPool == nil {
            let poolAttrs: [CFString: Any] = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA]
            let attrs: [CFString: Any] = [
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
                kCVPixelBufferPoolMinimumBufferCountKey: 3,
            ]
            CVPixelBufferPoolCreate(kCFAllocatorDefault, poolAttrs as CFDictionary, attrs as CFDictionary, &pixelPool)
        }
        guard let pool = pixelPool else { return nil }
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pb)
        guard let pb else { return nil }

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pb),
            width: w, height: h,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        return pb
    }
}
