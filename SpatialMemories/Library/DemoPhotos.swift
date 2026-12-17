import Foundation
import CoreGraphics
import UIKit

/// Generated stand-in photos, so the app works in the simulator and without Photos access.
/// Each "photo" is 2048 × 1536 at full resolution, like a real camera image scaled down,
/// which makes the eager-vs-lazy loading difference visible in the benchmark.
enum DemoPhotos {
    static let count = 60
    static let fullSize = CGSize(width: 2048, height: 1536)
    static let places = ["Hanoi", "Da Lat", "Ho Chi Minh City", "Hoi An", "Tokyo", "San Francisco"]

    static func makeItems() -> [PhotoItem] {
        let now = Date()
        return (0..<count).map { i in
            PhotoItem(
                id: "demo-\(i)",
                source: .demo(seed: i),
                // spread over the last ~2 years, a few photos per month
                date: now.addingTimeInterval(-Double(i) * 12 * 24 * 3600),
                place: places[(i * 7 + i / 5) % places.count],
                isVideo: false,
                pixelWidth: Int(fullSize.width),
                pixelHeight: Int(fullSize.height)
            )
        }
    }

    /// Apple's public HLS sample stream, used when the library has no videos.
    static func makeVideos() -> [PhotoItem] {
        let url = URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_adv_example_hevc/master.m3u8")!
        return [PhotoItem(id: "demo-video", source: .remoteVideo(url), date: Date(), place: "Sample stream",
                          isVideo: true, pixelWidth: 1920, pixelHeight: 1080)]
    }

    /// Draws demo photo `seed` with its longest side at most `maxPixel`.
    static func render(seed: Int, maxPixel: CGFloat) -> CGImage? {
        let scale = min(1, maxPixel / max(fullSize.width, fullSize.height))
        let size = CGSize(width: (fullSize.width * scale).rounded(), height: (fullSize.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        var rng = SeededGenerator(seed: UInt64(seed + 1))
        let hue = CGFloat(seed % 12) / 12
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            // sky-to-ground gradient
            let colors = [
                UIColor(hue: hue, saturation: 0.55, brightness: 0.95, alpha: 1).cgColor,
                UIColor(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.45, alpha: 1).cgColor,
            ] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            // "objects" in the scene (bigger = closer), handy for the depth and identify features
            for _ in 0..<7 {
                let r = CGFloat.random(in: 0.05...0.22, using: &rng) * size.width
                let x = CGFloat.random(in: 0...1, using: &rng) * size.width
                let y = size.height * 0.45 + CGFloat.random(in: 0...0.5, using: &rng) * size.height
                UIColor(white: CGFloat.random(in: 0.2...1, using: &rng), alpha: 0.35).setFill()
                cg.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
            let label = "Memory #\(seed + 1)" as NSString
            label.draw(at: CGPoint(x: size.width * 0.05, y: size.height * 0.06), withAttributes: [
                .font: UIFont.boldSystemFont(ofSize: size.height * 0.07),
                .foregroundColor: UIColor.white.withAlphaComponent(0.9),
            ])
        }
        return image.cgImage
    }
}

/// Small deterministic random generator so every demo photo looks the same on every run.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
