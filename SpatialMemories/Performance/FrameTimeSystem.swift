import Foundation
import RealityKit

/// Records how long each RealityKit frame took (the time between updates).
/// Vision Pro renders at 90 Hz, so a smooth frame is ≤ 11.1 ms.
/// For GPU-side detail use Instruments → RealityKit Trace (see README).
final class FrameTimeSystem: System {
    init(scene: Scene) {}

    func update(context: SceneUpdateContext) {
        FrameStats.shared.record(context.deltaTime)
    }
}

/// Thread-safe ring buffer of recent frame times.
final class FrameStats: @unchecked Sendable {
    static let shared = FrameStats()

    private let lock = NSLock()
    private var samples: [Double] = []
    private let capacity = 5_000

    func record(_ seconds: TimeInterval) {
        guard seconds > 0, seconds < 1 else { return } // skip pauses
        lock.lock(); defer { lock.unlock() }
        samples.append(seconds * 1000)
        if samples.count > capacity { samples.removeFirst(samples.count - capacity) }
    }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        samples.removeAll()
    }

    struct Summary {
        let frames: Int
        let medianMs: Double
        let p95Ms: Double
        let fps: Double
        /// Frames longer than 1.5× the 90 Hz budget (16.7 ms): visible hitches.
        let hitchPercent: Double
    }

    func summary() -> Summary? {
        lock.lock(); let s = samples.sorted(); lock.unlock()
        guard !s.isEmpty else { return nil }
        let mean = s.reduce(0, +) / Double(s.count)
        return Summary(
            frames: s.count,
            medianMs: s[s.count / 2],
            p95Ms: s[min(s.count - 1, Int(Double(s.count) * 0.95))],
            fps: 1000 / mean,
            hitchPercent: Double(s.filter { $0 > 16.7 }.count) / Double(s.count) * 100
        )
    }
}

/// The app's current memory footprint (the number Xcode's memory gauge and Jetsam use).
enum MemoryMonitor {
    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576
    }
}
