import SwiftUI
import RealityKit

/// 1. Spatial photo wall. Photos float around you, grouped by date or place.
/// Pinch (look + tap fingers) a photo to bring it forward; pinch again to send it back.
struct PhotoWallView: View {
    @Environment(AppModel.self) private var model

    @State private var root = Entity()
    @State private var photoEntities: [String: ModelEntity] = [:]
    @State private var homeTransforms: [String: Transform] = [:]
    @State private var focusedID: String?

    /// Longest side of the thumbnails used on the wall. A 0.32 m photo at 2.2 m covers
    /// about 8°, roughly 280 display pixels on Vision Pro, so 384 px is already sharp.
    static let thumbnailPixels: CGFloat = 384
    /// "Full resolution" for the eager (unoptimized) mode and for the focused photo.
    static let fullPixels: CGFloat = 4096

    var body: some View {
        RealityView { content in
            content.add(root)
        }
        .gesture(
            SpatialTapGesture()
                .targetedToAnyEntity()
                .onEnded { value in
                    Task { await toggleFocus(value.entity) }
                }
        )
        // Rebuild when the grouping or loading mode changes, or the benchmark asks for it
        .task(id: "\(model.grouping.rawValue)-\(model.lazyThumbnails)-\(model.wallVersion)") {
            await build()
        }
        .onAppear { model.isWallOpen = true }
        .onDisappear { model.isWallOpen = false }
    }

    // MARK: Build

    private func build() async {
        // Drop the old wall so its textures can be freed
        root.children.removeAll()
        photoEntities = [:]
        homeTransforms = [:]
        focusedID = nil
        model.wallStats = nil

        let photos = model.library.photos
        let (slots, headers) = PhotoWallLayout().layout(photos, by: model.grouping)

        for header in headers {
            root.addChild(makeLabel(header.title, at: header.position, orientation: header.orientation))
        }

        // Create every frame right away with a grey placeholder, then fill in textures
        for slot in slots {
            let entity = ModelEntity(
                mesh: .generatePlane(width: slot.size.x, height: slot.size.y, cornerRadius: 0.012),
                materials: [UnlitMaterial(color: .gray)]
            )
            entity.name = slot.item.id
            entity.transform = Transform(scale: .one, rotation: slot.orientation, translation: slot.position)
            entity.components.set(InputTargetComponent())
            entity.components.set(HoverEffectComponent())
            entity.generateCollisionShapes(recursive: false)
            root.addChild(entity)
            photoEntities[slot.item.id] = entity
            homeTransforms[slot.item.id] = entity.transform
        }

        // Load textures. Lazy mode = small thumbnails; eager mode = full resolution for every photo.
        let maxPixel = model.lazyThumbnails ? Self.thumbnailPixels : Self.fullPixels
        let start = Date()
        var textureBytes = 0
        for slot in slots {
            if Task.isCancelled { return }
            guard let image = await model.library.image(for: slot.item, maxPixel: maxPixel),
                  let material = try? await Self.material(for: image) else { continue }
            photoEntities[slot.item.id]?.model?.materials = [material]
            textureBytes += image.width * image.height * 4
        }
        if Task.isCancelled { return }
        model.wallStats = WallLoadStats(
            photoCount: slots.count,
            lazyThumbnails: model.lazyThumbnails,
            loadSeconds: Date().timeIntervalSince(start),
            textureBytes: textureBytes
        )
    }

    static func material(for image: CGImage) async throws -> UnlitMaterial {
        let texture = try await TextureResource(image: image, options: .init(semantic: .color))
        var material = UnlitMaterial()
        material.color = .init(texture: .init(texture))
        return material
    }

    private func makeLabel(_ text: String, at position: SIMD3<Float>, orientation: simd_quatf) -> Entity {
        let mesh = MeshResource.generateText(
            text, extrusionDepth: 0.002, font: .systemFont(ofSize: 0.05, weight: .semibold),
            containerFrame: .zero, alignment: .center, lineBreakMode: .byTruncatingTail
        )
        let label = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: .white)])
        // Center the text on its position
        let bounds = label.visualBounds(relativeTo: nil)
        let holder = Entity()
        holder.transform = Transform(scale: .one, rotation: orientation, translation: position)
        label.position = -bounds.center
        holder.addChild(label)
        return holder
    }

    // MARK: Focus (pinch to bring forward)

    private func toggleFocus(_ entity: Entity) async {
        guard let entity = entity as? ModelEntity, let id = photoEntities.first(where: { $0.value === entity })?.key
        else { return }

        if focusedID == id {
            await sendBack(id)
            return
        }
        if let current = focusedID { await sendBack(current) }
        focusedID = id

        // Fly to 0.9 m in front of the viewer, in the photo's direction, at eye level
        guard let home = homeTransforms[id] else { return }
        let direction = simd_normalize(SIMD3<Float>(home.translation.x, 0, home.translation.z))
        var target = home
        target.translation = direction * 0.9 + SIMD3<Float>(0, 1.45, 0)
        target.scale = SIMD3<Float>(repeating: 2.2)
        entity.move(to: target, relativeTo: root, duration: 0.45, timingFunction: .easeInOut)

        // Lazy mode: load the full-resolution image only for the photo you're looking at
        if model.lazyThumbnails, let item = model.library.item(id: id),
           let image = await model.library.image(for: item, maxPixel: Self.fullPixels),
           focusedID == id,
           let material = try? await Self.material(for: image) {
            entity.model?.materials = [material]
        }
    }

    private func sendBack(_ id: String) async {
        guard let entity = photoEntities[id], let home = homeTransforms[id] else { return }
        entity.move(to: home, relativeTo: root, duration: 0.35, timingFunction: .easeInOut)
        if focusedID == id { focusedID = nil }
        // Lazy mode: swap back to the thumbnail so the full-size texture is freed
        if model.lazyThumbnails, let item = model.library.item(id: id),
           let image = await model.library.image(for: item, maxPixel: Self.thumbnailPixels),
           let material = try? await Self.material(for: image) {
            entity.model?.materials = [material]
        }
    }
}
