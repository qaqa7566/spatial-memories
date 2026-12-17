# 🕶️ Spatial Memories (visionOS)

An Apple Vision Pro app that turns your photo library into a space you can walk through. Photos float around you, single photos pop out into 3D with on-device depth estimation, you can tap objects to identify them, and videos play on floating panels. The repo also includes a measured before/after performance write-up.

Built with **SwiftUI, RealityKit, Core ML, Vision, AVKit and PhotoKit**.

> **Status:** first version. CI builds the app for visionOS (0 errors, 0 warnings) and runs the benchmark in the Apple Vision Pro simulator on every push (see the Actions tab). It has also been run in Xcode's Vision Pro simulator on a MacBook Pro. Real-device numbers are still _to measure_.

## Features

| # | Feature | What it does | Apple tech |
|---|---|---|---|
| 1 | **Spatial photo wall** | Photos float on an arc around you, in columns grouped by **month** or **place**. Pinch a photo to bring it forward at eye level; pinch again to send it back. | RealityKit, `ImmersiveSpace`, `SpatialTapGesture`, PhotoKit |
| 2 | **Depth pop-out** | Estimates depth from a regular 2D photo, splits it into depth layers and stacks them in a volume, so you see real parallax as you move around it. | Core ML (Depth Anything V2), Vision, RealityKit volume |
| 3 | **Tap to identify** | Pinch an object in a photo. Vision isolates that object, recognizes it, outlines it and shows an info card right next to it. | Vision: `VNGenerateForegroundInstanceMaskRequest` + `VNClassifyImageRequest` |
| 4 | **Video memories** | Plays the videos from your library on a floating panel you can move and resize. | AVKit `VideoPlayer`, PhotoKit |
| 5 | **Performance write-up** | Built-in benchmark that compares full-resolution loading (before) with lazy thumbnails (after) and measures load time, memory and frame times. | RealityKit `System`, `task_info`, Instruments |

With no Photos access (or in the simulator), the app uses **60 generated demo photos** (2048 × 1536) spread over 6 places and about 2 years, plus Apple's public sample video stream.

## How it works

**1. Photo wall.** `PhotoWallLayout` groups photos, splits long groups into columns of 5, and spaces the columns on an arc 2.2 m around you, each angled to face you. Every photo is a `ModelEntity` plane with an `InputTargetComponent`, so a pinch on it triggers a `SpatialTapGesture`.

**2. Depth pop-out.** The Depth Anything V2 Core ML model predicts relative depth (larger = closer) for the photo. `LayeredScene` makes _N_ layers: layer 0 is the full photo (so there are never holes), and each later layer keeps only pixels closer than its threshold. The layers are cut out with an alpha-tested mask texture and spread along Z. A slider changes how far they pop out.

**3. Tap to identify.** The foreground instance mask tells which object is under your finger. Vision cuts that object out of the background and classifies only the cut-out, which is more accurate than classifying the whole photo. If nothing is under the tap, it classifies a region around the tap instead. The card shows the top guesses, the confidence and a "Learn more" link.

**4. Video memories.** `PHImageManager.requestPlayerItem` gives an `AVPlayerItem` for each library video, which plays in a SwiftUI `VideoPlayer` window.

## Performance write-up

**Problem.** The first version decoded every photo on the wall at full resolution. A 0.32 m photo seen from 2.2 m covers only about 8° of your view, which is roughly 280 display pixels on Vision Pro, so a 2048 px (or 4032 px) texture wastes over 95% of its memory.

**Optimization.** The wall now loads **384 px thumbnails** and loads full resolution **only for the photo you bring forward**, swapping back to the thumbnail when you send it back. Toggle it under _Photo wall → Lazy thumbnails_.

**Decoded texture memory for the 60 demo photos** (calculated as width × height × 4 bytes, before GPU mipmaps):

| Version | Per photo | 60 photos |
|---|---|---|
| Before: full resolution (2048 × 1536) | 12.0 MB | **720 MB** |
| After: lazy thumbnails (384 × 288) | 0.42 MB | **25 MB (−96.5%)** |

**Measured results.** Open the photo wall, go to the _Performance_ tab and press **Run benchmark**. It runs both versions back to back and prints a Markdown table to the Xcode console. CI does the same automatically: it launches the app with `-autoBenchmark` in the Vision Pro simulator (GitHub `macos-15` runner, Xcode 16.4, visionOS 2.5 simulator, Release build, 60 demo photos).

| Where | Version | Load time (60 photos) | Decoded textures |
|---|---|---|---|
| Vision Pro simulator (CI) | Before: full resolution | 9.18 s | 720 MB |
| Vision Pro simulator (CI) | After: lazy thumbnails | **3.76 s (−59%)** | **25 MB (−96.5%)** |
| Vision Pro simulator, MacBook Pro M5 Pro (Xcode, visionOS 26.5, 2 runs) | Before: full resolution | 3.06 s / 3.10 s | 720 MB |
| Vision Pro simulator, MacBook Pro M5 Pro (Xcode, visionOS 26.5, 2 runs) | After: lazy thumbnails | **1.28 s / 1.48 s (−55%)** | **25 MB (−96.5%)** |
| Apple Vision Pro | Before / After | _to measure_ | 720 MB / 25 MB |

**What the simulator could _not_ measure, and why** (this was a lesson in itself):
- **Memory:** the app's own memory footprint stayed around 71–73 MB in both versions. On visionOS, RealityKit uploads textures to a separate render process, and the decoded `CGImage`s are freed after upload, so `phys_footprint` never sees the 720 MB. To measure it, use Instruments (VM Tracker / Allocations on the whole system) or Xcode's memory report on a device.
- **Frame time:** the simulator renders on demand: RealityKit only ticks when something on screen changes. So the frame-time numbers swing a lot from run to run, in CI (505 ms "before", no samples "after") and on the Mac too (the "after" median was 17 ms in one run and 139 ms in the next). Only the "before" runs were consistently slow, at about 500 ms per frame while 720 MB of textures loaded. Measure real frame time with Instruments → RealityKit Trace on a Vision Pro.

| Device | Version | Load time | Memory (Instruments) | Frame time median / p95 | Hitches |
|---|---|---|---|---|---|
| Vision Pro simulator on a Mac | Before / After | 3.08 → 1.38 s (avg) | 67–68 MB both (see note above) | noisy: 483–500 ms → 17–139 ms median | 57–58% → 19–70% |
| Apple Vision Pro | Before / After | _to measure_ | | | |

**Profiling with Instruments** (Xcode → Product → Profile):
1. **RealityKit Trace** template: check frame time, GPU time and _Bottlenecks_ while the wall loads and while you move a photo.
2. **Allocations** + **VM Tracker**: compare _IOSurface / IOAccelerator_ (texture) memory between the two versions.
3. **Time Profiler**: confirm image decoding happens off the main thread (`DemoPhotos.render` runs in a detached task; PhotoKit decodes in the background).
4. Add screenshots of the before/after traces to `docs/` and link them here.

**Next ideas:** load thumbnails only for columns in your field of view, use a `PHCachingImageManager` cache window, and reuse one texture per photo between the wall and the pickers.

## Run it

Requirements: a Mac with **Xcode 16+** (with the visionOS platform installed) and **XcodeGen**.

```bash
brew install xcodegen
git clone https://github.com/qaqa7566/spatial-memories.git
cd spatial-memories
xcodegen generate          # creates SpatialMemories.xcodeproj from project.yml
open SpatialMemories.xcodeproj
```

Choose the **Apple Vision Pro** simulator or your device, then press Run.

**Depth model (for feature 2):** download `DepthAnythingV2SmallF16.mlpackage` from Apple's Core ML models on Hugging Face (`apple/coreml-depth-anything-v2-small`), put it in `SpatialMemories/Models/`, and run `xcodegen generate` again. It's about 50 MB, so it isn't committed. Everything else works without it.

**Simulator notes:** the simulator has no hands, so look-and-pinch is simulated with a click. Vision's instance masks may only work on a real device; without one, Tap to identify falls back to classifying the area around the tap.

## Project structure

```
project.yml                 – XcodeGen spec (the .xcodeproj is generated, not committed)
SpatialMemories/
  App/            SpatialMemoriesApp (windows + immersive space), AppModel, ContentView (tabs)
  Library/        PhotoLibrary (PhotoKit), PhotoItem, DemoPhotos (generated demo content)
  PhotoWall/      PhotoWallView (RealityKit), PhotoWallLayout (arc + grouping)
  DepthPopOut/    DepthEstimator (Core ML), LayeredScene (depth layers), DepthPopOutView (volume)
  TapToIdentify/  ObjectRecognizer (Vision), TapToIdentifyView (info card in context)
  VideoMemories/  VideoMemoriesView (AVKit)
  Performance/    FrameTimeSystem + MemoryMonitor, BenchmarkRunner (before/after)
  Models/         put the Core ML depth model here
```

## Roadmap

- [x] Photo wall grouped by date / place, pinch to bring forward
- [x] Depth pop-out with Core ML + layered RealityKit scene
- [x] Tap to identify with Vision instance masks + classification
- [x] Video panel with AVKit
- [x] Benchmark: full resolution vs lazy thumbnails
- [x] CI: build + simulator benchmark on every push
- [ ] Device numbers + Instruments screenshots (memory, frame time)
- [ ] City names for places (reverse-geocode one photo per group)
- [ ] Depth pop-out as a displaced mesh instead of layers
- [ ] Pin videos onto the photo wall (`VideoPlayerComponent`)

## What I learned

- The first CI build caught a real bug: `Scene` is ambiguous when you import both SwiftUI and RealityKit (fixed with `SwiftUI.Scene`).
- Lazy thumbnails cut loading time by 59%, but the app's memory number didn't move, because RealityKit keeps textures in a separate render process. Choosing the right measuring tool matters as much as the optimization itself.
<!-- Add your own points as you keep building. -->

## Credits

- Depth model: [Depth Anything V2](https://github.com/DepthAnything/Depth-Anything-V2) (small, Apache-2.0), Core ML conversion by Apple
- Sample video: Apple's public HLS example stream
