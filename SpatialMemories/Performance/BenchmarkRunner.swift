import Foundation
import Observation

/// 5. Performance write-up: runs the photo wall twice, before and after the optimization,
/// and measures each run the same way.
///
///  • "Before": every photo loaded at full resolution up front (lazyThumbnails = false)
///  • "After":  small thumbnails, with full resolution only for the photo you bring forward
///
/// Each run records the load time, the memory footprint once loaded, the decoded texture size, and
/// RealityKit frame times over 10 seconds. Results are shown in the app and printed to the Xcode
/// console as a Markdown table to paste into the README.
@MainActor
@Observable
final class BenchmarkRunner {
    struct Run: Identifiable {
        let id = UUID()
        let label: String
        let photos: Int
        let loadSeconds: Double
        let memoryBeforeMB: Double
        let memoryAfterMB: Double
        let textureMB: Double
        let frames: FrameStats.Summary?
    }

    private(set) var runs: [Run] = []
    private(set) var status = "Not run yet"
    private(set) var isRunning = false

    /// Opens/uses the photo wall (it must already be open) and measures both modes.
    func run(model: AppModel, measureSeconds: Double = 10) async {
        guard model.isWallOpen else { status = "Open the photo wall first"; return }
        isRunning = true
        runs = []
        defer { isRunning = false }

        for lazy in [false, true] {
            let label = lazy ? "After: lazy thumbnails" : "Before: full resolution"
            status = "\(label): loading…"

            model.lazyThumbnails = lazy
            model.wallStats = nil
            try? await Task.sleep(for: .seconds(1.5)) // let the old wall's memory be released
            let memoryBefore = MemoryMonitor.footprintMB()
            model.wallVersion += 1

            // Wait until the wall reports that every photo is loaded (max 2 minutes)
            var waited = 0.0
            while model.wallStats == nil && waited < 120 {
                try? await Task.sleep(for: .milliseconds(200))
                waited += 0.2
            }
            guard let stats = model.wallStats else { status = "Timed out"; return }
            let memoryAfter = MemoryMonitor.footprintMB()

            status = "\(label): measuring frame times…"
            FrameStats.shared.reset()
            try? await Task.sleep(for: .seconds(measureSeconds))

            runs.append(Run(
                label: label,
                photos: stats.photoCount,
                loadSeconds: stats.loadSeconds,
                memoryBeforeMB: memoryBefore,
                memoryAfterMB: memoryAfter,
                textureMB: Double(stats.textureBytes) / 1_048_576,
                frames: FrameStats.shared.summary()
            ))
        }
        model.lazyThumbnails = true
        status = "Done"
        print("BENCHMARK_TABLE_BEGIN")
        print(markdownTable)
        print("BENCHMARK_TABLE_END")
    }

    var markdownTable: String {
        var lines = [
            "| Version | Photos | Load time | Memory after load | Decoded textures | Frame time median / p95 | FPS | Hitches (>16.7 ms) |",
            "|---|---|---|---|---|---|---|---|",
        ]
        for r in runs {
            let f = r.frames
            lines.append(String(
                format: "| %@ | %d | %.2f s | %.0f MB (+%.0f) | %.0f MB | %@ | %@ | %@ |",
                r.label, r.photos, r.loadSeconds, r.memoryAfterMB, r.memoryAfterMB - r.memoryBeforeMB, r.textureMB,
                f.map { String(format: "%.1f / %.1f ms", $0.medianMs, $0.p95Ms) } ?? "–",
                f.map { String(format: "%.0f", $0.fps) } ?? "–",
                f.map { String(format: "%.1f%%", $0.hitchPercent) } ?? "–"
            ))
        }
        return lines.joined(separator: "\n")
    }
}
