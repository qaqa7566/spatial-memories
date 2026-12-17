import SwiftUI

/// Main window: one tab per feature.
struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace

    var body: some View {
        TabView {
            PhotoWallControls()
                .tabItem { Label("Photo wall", systemImage: "photo.stack") }
            PhotoPicker(title: "Depth pop-out",
                        subtitle: "Pick a photo to turn it into a 3D layered scene (Core ML depth estimation).",
                        windowID: WindowID.depth)
                .tabItem { Label("Depth", systemImage: "cube.transparent") }
            PhotoPicker(title: "Tap to identify",
                        subtitle: "Pick a photo, then pinch any object in it to recognize it with Vision.",
                        windowID: WindowID.identify)
                .tabItem { Label("Identify", systemImage: "viewfinder") }
            VideoList()
                .tabItem { Label("Videos", systemImage: "play.rectangle") }
            PerformanceView()
                .tabItem { Label("Performance", systemImage: "speedometer") }
        }
        .task { await runAutoBenchmarkIfRequested() }
    }

    /// `-autoBenchmark` launch argument: open the wall, run both versions, print results, done.
    private func runAutoBenchmarkIfRequested() async {
        guard AppModel.isAutoBenchmark else { return }
        while !model.library.isLoaded { try? await Task.sleep(for: .milliseconds(200)) }
        _ = await openImmersiveSpace(id: WindowID.photoWall)
        while !model.isWallOpen { try? await Task.sleep(for: .milliseconds(200)) }
        try? await Task.sleep(for: .seconds(3)) // let the first wall finish loading
        await model.benchmark.run(model: model)
        print("BENCHMARK_DONE")
    }
}

// MARK: 1. Photo wall controls

private struct PhotoWallControls: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 24) {
            Text("Spatial photo wall").font(.largeTitle.bold())
            Text("Your photos float around you, grouped by date or place. Pinch a photo to bring it closer.")
                .foregroundStyle(.secondary)
            if model.library.usingDemoContent {
                Label("Showing \(DemoPhotos.count) demo photos (no Photos access or an empty library)", systemImage: "info.circle")
                    .font(.callout)
            }
            Picker("Group by", selection: $model.grouping) {
                ForEach(GroupingMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 320)

            Toggle("Lazy thumbnails (optimized)", isOn: $model.lazyThumbnails)
                .frame(width: 360)

            Button(model.isWallOpen ? "Close photo wall" : "Open photo wall") {
                Task {
                    if model.isWallOpen {
                        await dismissImmersiveSpace()
                    } else {
                        _ = await openImmersiveSpace(id: WindowID.photoWall)
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.library.isLoaded)

            if let stats = model.wallStats {
                Text(String(format: "%d photos loaded in %.2f s · %.0f MB of textures",
                            stats.photoCount, stats.loadSeconds, Double(stats.textureBytes) / 1_048_576))
                    .font(.callout.monospacedDigit())
            }
        }
        .padding(40)
    }
}

// MARK: 2 & 3. Pick a photo, open a feature window

private struct PhotoPicker: View {
    let title: String
    let subtitle: String
    let windowID: String
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.largeTitle.bold())
            Text(subtitle).foregroundStyle(.secondary)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                    ForEach(model.library.photos) { item in
                        Button {
                            openWindow(id: windowID, value: item.id)
                        } label: {
                            Thumbnail(item: item)
                        }
                        .buttonStyle(.plain)
                        .hoverEffect()
                    }
                }
            }
        }
        .padding(32)
    }
}

/// Loads its image only when it scrolls into view (LazyVGrid creates views on demand).
struct Thumbnail: View {
    let item: PhotoItem
    @Environment(AppModel.self) private var model
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(.quaternary)
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            }
        }
        .frame(height: 120)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .task { image = await model.library.image(for: item, maxPixel: 320) }
    }
}

// MARK: 4. Videos

private struct VideoList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 20) {
            Text("Video memories").font(.largeTitle.bold())
            Text("\(model.library.videos.count) videos").foregroundStyle(.secondary)
            Button("Open video panel") {
                openWindow(id: WindowID.video, value: model.library.videos.first?.id ?? "")
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.library.videos.isEmpty)
        }
        .padding(40)
    }
}

// MARK: 5. Performance

private struct PerformanceView: View {
    @Environment(AppModel.self) private var model
    @State private var live: FrameStats.Summary?
    @State private var memoryMB: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Performance").font(.largeTitle.bold())
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                GridRow { Text("Memory footprint"); Text(String(format: "%.0f MB", memoryMB)) }
                GridRow { Text("Frame time (median / p95)"); Text(live.map { String(format: "%.1f / %.1f ms", $0.medianMs, $0.p95Ms) } ?? "–") }
                GridRow { Text("FPS"); Text(live.map { String(format: "%.0f", $0.fps) } ?? "–") }
            }
            .font(.body.monospacedDigit())

            Divider()
            Text("Before/after benchmark").font(.title2.bold())
            Text("Open the photo wall, then run. It measures full-resolution loading (before) vs lazy thumbnails (after).")
                .foregroundStyle(.secondary)
            HStack {
                Button("Run benchmark") { Task { await model.benchmark.run(model: model) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.benchmark.isRunning || !model.isWallOpen)
                Text(model.benchmark.status).font(.callout)
            }
            if !model.benchmark.runs.isEmpty {
                Text(model.benchmark.markdownTable)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
            Spacer()
        }
        .padding(32)
        .task {
            // Refresh the live numbers twice a second
            while !Task.isCancelled {
                memoryMB = MemoryMonitor.footprintMB()
                live = FrameStats.shared.summary()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}
