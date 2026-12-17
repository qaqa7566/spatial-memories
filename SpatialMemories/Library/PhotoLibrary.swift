import Foundation
import Photos
import CoreLocation
import UIKit
import AVFoundation
import Observation

/// Loads photos and videos from the user's library. Falls back to generated demo photos
/// when access is denied or the library is nearly empty (for example in the simulator).
@MainActor
@Observable
final class PhotoLibrary {
    private(set) var items: [PhotoItem] = []
    private(set) var usingDemoContent = false
    private(set) var isLoaded = false

    @ObservationIgnored private let imageManager = PHCachingImageManager()

    var photos: [PhotoItem] { items.filter { !$0.isVideo } }
    var videos: [PhotoItem] { items.filter { $0.isVideo } }

    func item(id: String?) -> PhotoItem? {
        guard let id else { return nil }
        return items.first { $0.id == id }
    }

    // MARK: Loading the list

    func load(limit: Int = 120, forceDemo: Bool = false) async {
        guard !isLoaded else { return }
        defer { isLoaded = true }
        if forceDemo {
            loadDemo()
            return
        }

        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            loadDemo()
            return
        }

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = limit
        let assets = PHAsset.fetchAssets(with: options)

        var loaded: [PhotoItem] = []
        assets.enumerateObjects { asset, _, _ in
            guard asset.mediaType == .image || asset.mediaType == .video else { return }
            loaded.append(PhotoItem(
                id: asset.localIdentifier,
                source: .photos(localIdentifier: asset.localIdentifier),
                date: asset.creationDate ?? .distantPast,
                place: Self.placeLabel(asset.location),
                isVideo: asset.mediaType == .video,
                pixelWidth: asset.pixelWidth,
                pixelHeight: asset.pixelHeight
            ))
        }

        if loaded.filter({ !$0.isVideo }).count < 8 {
            loadDemo()
        } else {
            items = loaded
            if videos.isEmpty { items += DemoPhotos.makeVideos() }
        }
    }

    private func loadDemo() {
        items = DemoPhotos.makeItems() + DemoPhotos.makeVideos()
        usingDemoContent = true
    }

    /// Coarse place label from coordinates (about 11 km precision). Rounding keeps photos
    /// from the same city together without a slow reverse-geocoding call for every photo.
    /// Improvement idea: reverse-geocode one photo per group with CLGeocoder for a city name.
    nonisolated static func placeLabel(_ location: CLLocation?) -> String {
        guard let c = location?.coordinate else { return "Unknown place" }
        return String(format: "%.1f°, %.1f°", c.latitude, c.longitude)
    }

    // MARK: Images

    /// Returns the image scaled so its longest side is at most `maxPixel`.
    func image(for item: PhotoItem, maxPixel: CGFloat) async -> CGImage? {
        switch item.source {
        case .demo(let seed):
            return await Task.detached(priority: .userInitiated) {
                DemoPhotos.render(seed: seed, maxPixel: maxPixel)
            }.value

        case .photos(let localIdentifier):
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject
            else { return nil }
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat // handler is called exactly once
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            let target = CGSize(width: maxPixel, height: maxPixel)
            return await withCheckedContinuation { continuation in
                imageManager.requestImage(for: asset, targetSize: target, contentMode: .aspectFit, options: options) { image, _ in
                    continuation.resume(returning: image?.cgImage)
                }
            }

        case .remoteVideo:
            return DemoPhotos.render(seed: 999, maxPixel: maxPixel)
        }
    }

    // MARK: Videos

    func playerItem(for item: PhotoItem) async -> AVPlayerItem? {
        switch item.source {
        case .remoteVideo(let url):
            return AVPlayerItem(url: url)
        case .photos(let localIdentifier):
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject
            else { return nil }
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .automatic
            return await withCheckedContinuation { continuation in
                PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                    continuation.resume(returning: item)
                }
            }
        case .demo:
            return nil
        }
    }
}
