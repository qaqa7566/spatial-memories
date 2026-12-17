import Foundation
import Vision
import CoreGraphics
import CoreVideo

/// What Vision found at the tapped point.
struct Identification: Sendable {
    struct Guess: Sendable, Hashable {
        let label: String
        let confidence: Float
    }
    let guesses: [Guess]                 // best first
    /// Object outline box, normalized 0...1 with a top-left origin (SwiftUI coordinates).
    let boundingBox: CGRect
    let isolatedObject: Bool             // true when Vision separated the object from the background
    let seconds: Double

    var best: Guess? { guesses.first }
}

/// 3. Tap to identify, built with Apple's Vision framework:
///  1. VNGenerateForegroundInstanceMaskRequest finds separate objects in the photo.
///  2. The object under your finger is cut out (or, if none, a region around the tap is cropped).
///  3. VNClassifyImageRequest names what's in that cut-out.
actor ObjectRecognizer {
    static let shared = ObjectRecognizer()

    /// `point` is normalized 0...1 with a top-left origin.
    func identify(in image: CGImage, at point: CGPoint) throws -> Identification {
        let start = Date()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])

        var cropBuffer: CVPixelBuffer?
        var box = Self.fallbackBox(around: point)

        // 1–2. Find the object instance under the tap
        let maskRequest = VNGenerateForegroundInstanceMaskRequest()
        try? handler.perform([maskRequest])
        if let observation = maskRequest.results?.first,
           let instance = Self.instance(at: point, in: observation.instanceMask), instance != 0 {
            cropBuffer = try? observation.generateMaskedImage(
                ofInstances: IndexSet(integer: instance), from: handler, croppedToInstancesExtent: true
            )
            if let b = Self.boundingBox(of: instance, in: observation.instanceMask) { box = b }
        }

        // 3. Classify the cut-out (or the crop around the tap)
        let classify = VNClassifyImageRequest()
        if let cropBuffer {
            try VNImageRequestHandler(cvPixelBuffer: cropBuffer, options: [:]).perform([classify])
        } else {
            let rect = CGRect(x: box.minX * CGFloat(image.width), y: box.minY * CGFloat(image.height),
                              width: box.width * CGFloat(image.width), height: box.height * CGFloat(image.height))
            let crop = image.cropping(to: rect.integral) ?? image
            try VNImageRequestHandler(cgImage: crop, options: [:]).perform([classify])
        }

        let guesses = (classify.results ?? [])
            .filter { $0.confidence > 0.05 }
            .sorted { $0.confidence > $1.confidence }
            .prefix(4)
            .map { Identification.Guess(label: Self.pretty($0.identifier), confidence: $0.confidence) }

        return Identification(guesses: Array(guesses), boundingBox: box, isolatedObject: cropBuffer != nil,
                              seconds: Date().timeIntervalSince(start))
    }

    // MARK: Helpers

    /// Instance index (0 = background) at a normalized point. The mask is in image orientation.
    private static func instance(at point: CGPoint, in mask: CVPixelBuffer) -> Int? {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask)
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let x = min(w - 1, max(0, Int(point.x * CGFloat(w))))
        let y = min(h - 1, max(0, Int(point.y * CGFloat(h))))
        let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(mask))
        return Int(row.assumingMemoryBound(to: UInt8.self)[x])
    }

    private static func boundingBox(of instance: Int, in mask: CVPixelBuffer) -> CGRect? {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask)
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(mask)
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: UInt8.self)
            for x in 0..<w where Int(row[x]) == instance {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return CGRect(x: CGFloat(minX) / CGFloat(w), y: CGFloat(minY) / CGFloat(h),
                      width: CGFloat(maxX - minX + 1) / CGFloat(w), height: CGFloat(maxY - minY + 1) / CGFloat(h))
    }

    /// A square-ish region (30% of the photo) around the tap, kept inside the photo.
    private static func fallbackBox(around p: CGPoint) -> CGRect {
        let size: CGFloat = 0.3
        let x = min(max(p.x - size / 2, 0), 1 - size)
        let y = min(max(p.y - size / 2, 0), 1 - size)
        return CGRect(x: x, y: y, width: size, height: size)
    }

    /// "golden_retriever" → "Golden retriever"
    private static func pretty(_ identifier: String) -> String {
        let s = identifier.replacingOccurrences(of: "_", with: " ")
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}
