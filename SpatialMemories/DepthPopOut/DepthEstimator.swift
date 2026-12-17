import Foundation
import CoreML
import Vision
import CoreVideo
import CoreGraphics

/// A depth map with values from 0 (farthest) to 255 (closest).
struct DepthMap: Sendable {
    let width: Int
    let height: Int
    let values: [UInt8]

    /// Nearest-neighbour lookup with normalized coordinates (0...1, top-left origin).
    func value(atX x: Double, y: Double) -> UInt8 {
        let px = min(width - 1, max(0, Int(x * Double(width))))
        let py = min(height - 1, max(0, Int(y * Double(height))))
        return values[py * width + px]
    }
}

/// 2. Depth pop-out: estimates depth from a single regular photo with a Core ML model.
///
/// Uses Apple's Core ML conversion of Depth Anything V2 (small, Float16). Download
/// `DepthAnythingV2SmallF16.mlpackage` (see README) and put it in SpatialMemories/Models.
/// The model predicts *relative* depth (larger = closer), which is all a pop-out effect needs.
actor DepthEstimator {
    static let shared = DepthEstimator()
    static let modelName = "DepthAnythingV2SmallF16"

    enum DepthError: LocalizedError {
        case modelMissing, noResult, unsupportedFormat(OSType)
        var errorDescription: String? {
            switch self {
            case .modelMissing:
                return "Depth model not found. Download \(DepthEstimator.modelName).mlpackage into SpatialMemories/Models (see README)."
            case .noResult: return "The depth model returned no result."
            case .unsupportedFormat(let f): return "Unexpected depth output format (\(f))."
            }
        }
    }

    private var vnModel: VNCoreMLModel?
    private(set) var lastInferenceSeconds: Double = 0

    private func model() throws -> VNCoreMLModel {
        if let vnModel { return vnModel }
        // Xcode compiles the .mlpackage into a .mlmodelc inside the app bundle
        guard let url = Bundle.main.url(forResource: Self.modelName, withExtension: "mlmodelc") else {
            throw DepthError.modelMissing
        }
        let config = MLModelConfiguration()
        config.computeUnits = .all // let Core ML use the Neural Engine
        let model = try VNCoreMLModel(for: MLModel(contentsOf: url, configuration: config))
        vnModel = model
        return model
    }

    func estimateDepth(for image: CGImage) throws -> DepthMap {
        let request = VNCoreMLRequest(model: try model())
        request.imageCropAndScaleOption = .scaleFill

        let start = Date()
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        lastInferenceSeconds = Date().timeIntervalSince(start)

        if let observation = request.results?.first as? VNPixelBufferObservation {
            return try Self.normalize(observation.pixelBuffer)
        }
        if let observation = request.results?.first as? VNCoreMLFeatureValueObservation,
           let buffer = observation.featureValue.imageBufferValue {
            return try Self.normalize(buffer)
        }
        throw DepthError.noResult
    }

    /// Converts the model's raw output (16- or 32-bit floats, any range) into 0...255.
    static func normalize(_ buffer: CVPixelBuffer) throws -> DepthMap {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw DepthError.noResult }
        let format = CVPixelBufferGetPixelFormatType(buffer)

        var raw = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            let row = base.advanced(by: y * rowBytes)
            for x in 0..<width {
                switch format {
                case kCVPixelFormatType_OneComponent16Half, kCVPixelFormatType_DepthFloat16, kCVPixelFormatType_DisparityFloat16:
                    raw[y * width + x] = Float(row.assumingMemoryBound(to: Float16.self)[x])
                case kCVPixelFormatType_OneComponent32Float, kCVPixelFormatType_DepthFloat32, kCVPixelFormatType_DisparityFloat32:
                    raw[y * width + x] = row.assumingMemoryBound(to: Float.self)[x]
                case kCVPixelFormatType_OneComponent8:
                    raw[y * width + x] = Float(row.assumingMemoryBound(to: UInt8.self)[x])
                default:
                    throw DepthError.unsupportedFormat(format)
                }
            }
        }

        let lo = raw.min() ?? 0
        let hi = raw.max() ?? 1
        let range = max(hi - lo, .ulpOfOne)
        let values = raw.map { UInt8(max(0, min(255, (($0 - lo) / range) * 255))) }
        return DepthMap(width: width, height: height, values: values)
    }
}
