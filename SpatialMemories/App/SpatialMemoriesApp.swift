import SwiftUI
import RealityKit

@main
struct SpatialMemoriesApp: App {
    @State private var model = AppModel()

    init() {
        // Measures RealityKit frame times for the performance HUD and benchmark
        FrameTimeSystem.registerSystem()
    }

    var body: some SwiftUI.Scene {
        // Main control window (tabs for each feature)
        WindowGroup(id: WindowID.main) {
            ContentView()
                .environment(model)
                .task { await model.library.load(forceDemo: AppModel.isAutoBenchmark) }
        }
        .defaultSize(width: 1100, height: 720)

        // 2. Depth pop-out: a 3D volume you can walk around
        WindowGroup(id: WindowID.depth, for: String.self) { $photoID in
            DepthPopOutView(photoID: photoID)
                .environment(model)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 0.9, height: 0.7, depth: 0.5, in: .meters)

        // 3. Tap to identify
        WindowGroup(id: WindowID.identify, for: String.self) { $photoID in
            TapToIdentifyView(photoID: photoID)
                .environment(model)
        }
        .defaultSize(width: 1000, height: 760)

        // 4. Video memories: a floating video panel
        WindowGroup(id: WindowID.video, for: String.self) { $videoID in
            VideoMemoriesView(videoID: videoID)
                .environment(model)
        }
        .defaultSize(width: 1100, height: 680)

        // 1. Spatial photo wall: photos float around you
        ImmersiveSpace(id: WindowID.photoWall) {
            PhotoWallView()
                .environment(model)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)
    }
}

enum WindowID {
    static let main = "main"
    static let depth = "depth"
    static let identify = "identify"
    static let video = "video"
    static let photoWall = "photo-wall"
}
