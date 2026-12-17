import SwiftUI
import RealityKit

/// 2. Depth pop-out: turns a regular 2D photo into a layered 3D scene inside a volume.
struct DepthPopOutView: View {
    let photoID: String?
    @Environment(AppModel.self) private var model

    @State private var root = Entity()
    @State private var status = "Estimating depth…"
    @State private var layerCount = 8
    @State private var popOut: Float = 0.03          // meters between layers
    @State private var layerEntities: [ModelEntity] = []

    var body: some View {
        RealityView { content in
            content.add(root)
        } update: { _ in
            // Spread layers when the slider changes
            for (i, layer) in layerEntities.enumerated() {
                layer.position.z = Float(i) * popOut - Float(layerEntities.count) * popOut / 2
            }
        }
        .task(id: "\(photoID ?? "")-\(layerCount)") { await build() }
        .ornament(attachmentAnchor: .scene(.bottom)) {
            VStack(spacing: 10) {
                Text(status).font(.callout)
                HStack {
                    Text("Pop-out")
                    Slider(value: $popOut, in: 0...0.08).frame(width: 220)
                    Stepper("Layers: \(layerCount)", value: $layerCount, in: 2...16).frame(width: 200)
                }
            }
            .padding()
            .glassBackgroundEffect()
        }
    }

    private func build() async {
        guard let item = model.library.item(id: photoID) else { status = "Photo not found"; return }
        root.children.removeAll()
        layerEntities = []
        status = "Estimating depth…"

        guard let photo = await model.library.image(for: item, maxPixel: 1024) else { status = "Couldn't load photo"; return }
        do {
            let depth = try await DepthEstimator.shared.estimateDepth(for: photo)
            let seconds = await DepthEstimator.shared.lastInferenceSeconds
            let count = layerCount
            let layers = await Task.detached { LayeredScene.makeLayers(photo: photo, depth: depth, count: count) }.value

            // Photo fills 0.8 m of the volume's width
            let width: Float = 0.8
            let height = width * Float(photo.height) / Float(photo.width)
            var entities: [ModelEntity] = []
            for layer in layers {
                let colorTexture = try await TextureResource(image: layer.color, options: .init(semantic: .color))
                let maskTexture = try await TextureResource(image: layer.mask, options: .init(semantic: .raw))
                var material = UnlitMaterial()
                material.color = .init(texture: .init(colorTexture))
                material.blending = .transparent(opacity: .init(scale: 1, texture: .init(maskTexture)))
                material.opacityThreshold = 0.5 // hard cut-out edges, correct depth sorting
                let entity = ModelEntity(mesh: .generatePlane(width: width, height: height), materials: [material])
                entity.position.z = Float(layer.index) * popOut - Float(layers.count) * popOut / 2
                root.addChild(entity)
                entities.append(entity)
            }
            layerEntities = entities
            status = String(format: "Depth estimated in %.0f ms · %d layers · walk around the volume", seconds * 1000, layers.count)
        } catch {
            status = error.localizedDescription
        }
    }
}
