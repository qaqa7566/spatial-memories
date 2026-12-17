import SwiftUI
import Observation

enum GroupingMode: String, CaseIterable, Identifiable {
    case date = "Date"
    case place = "Place"
    var id: String { rawValue }
}

/// Numbers the photo wall reports after it finishes loading (used by the benchmark).
struct WallLoadStats: Equatable {
    var photoCount: Int
    var lazyThumbnails: Bool
    var loadSeconds: Double
    /// Decoded texture size: width × height × 4 bytes for every photo on the wall.
    var textureBytes: Int
}

@MainActor
@Observable
final class AppModel {
    let library = PhotoLibrary()

    // Photo wall
    var grouping: GroupingMode = .date
    var isWallOpen = false
    /// Bump to force the wall to rebuild (used by the benchmark).
    var wallVersion = 0
    var wallStats: WallLoadStats?

    // Performance optimization switch (see README → Performance write-up)
    //  true  = load small thumbnails for the wall, full resolution only for the photo you bring forward
    //  false = load every photo at full resolution up front (the "before" version)
    var lazyThumbnails = true

    // Benchmark
    var benchmark = BenchmarkRunner()

    /// Launch with `-autoBenchmark` to open the wall, run the before/after benchmark and print
    /// the results (used by CI in the Vision Pro simulator).
    static let isAutoBenchmark = ProcessInfo.processInfo.arguments.contains("-autoBenchmark")
}
