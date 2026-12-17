import Foundation
import CoreGraphics

/// Splits a photo into depth layers ("2.5D" pop-out).
///
/// Layer 0 is the whole photo (so there are never holes behind objects). Each next layer
/// keeps only the pixels that are closer than its threshold, and is placed a little further
/// toward the viewer. Looking around the volume then shows real parallax.
enum LayeredScene {
    struct Layer {
        let index: Int
        let color: CGImage
        /// White where the layer is visible, black where it is cut out.
        let mask: CGImage
    }

    static func makeLayers(photo: CGImage, depth: DepthMap, count: Int, maxPixel: Int = 1024) -> [Layer] {
        // Work at a texture-friendly size
        let scale = min(1, Double(maxPixel) / Double(max(photo.width, photo.height)))
        let w = Int(Double(photo.width) * scale)
        let h = Int(Double(photo.height) * scale)

        guard let rgba = rgbaPixels(photo, width: w, height: h) else { return [] }

        // Depth value for every output pixel
        var pixelDepth = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                pixelDepth[y * w + x] = depth.value(atX: (Double(x) + 0.5) / Double(w), y: (Double(y) + 0.5) / Double(h))
            }
        }

        var layers: [Layer] = []
        for i in 0..<count {
            let threshold = UInt8(Double(i) / Double(count) * 255)
            var mask = [UInt8](repeating: 0, count: w * h * 4)
            for p in 0..<(w * h) where i == 0 || pixelDepth[p] >= threshold {
                mask[p * 4] = 255; mask[p * 4 + 1] = 255; mask[p * 4 + 2] = 255; mask[p * 4 + 3] = 255
            }
            guard let colorImage = image(from: rgba, width: w, height: h),
                  let maskImage = image(from: mask, width: w, height: h) else { continue }
            layers.append(Layer(index: i, color: colorImage, mask: maskImage))
        }
        return layers
    }

    private static func rgbaPixels(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? pixels : nil
    }

    private static func image(from pixels: [UInt8], width: Int, height: Int) -> CGImage? {
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }
}
