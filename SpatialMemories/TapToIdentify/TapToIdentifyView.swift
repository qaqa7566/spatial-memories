import SwiftUI

/// 3. Tap to identify: tap any object in a photo, and Vision recognizes it and shows
/// information right next to it.
struct TapToIdentifyView: View {
    let photoID: String?
    @Environment(AppModel.self) private var model

    @State private var image: CGImage?
    @State private var tapPoint: CGPoint?          // normalized, top-left origin
    @State private var result: Identification?
    @State private var isWorking = false
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 12) {
            Text("Look at an object and pinch to identify it")
                .font(.headline)
            if let image {
                photo(image)
            } else {
                ProgressView()
            }
            if let errorText { Text(errorText).foregroundStyle(.red) }
        }
        .padding(24)
        .task(id: photoID) {
            guard let item = model.library.item(id: photoID) else { return }
            image = await model.library.image(for: item, maxPixel: 2048)
        }
    }

    private func photo(_ image: CGImage) -> some View {
        let aspect = CGFloat(image.width) / CGFloat(image.height)
        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(aspect, contentMode: .fit)
                    .frame(width: geo.size.width, height: geo.size.height)

                if let result {
                    let box = result.boundingBox
                    // Outline the object…
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(.yellow, lineWidth: 3)
                        .frame(width: box.width * geo.size.width, height: box.height * geo.size.height)
                        .offset(x: box.minX * geo.size.width, y: box.minY * geo.size.height)
                    // …and show the info card in context, right next to it
                    InfoCard(result: result)
                        .frame(width: 280)
                        .offset(x: min(box.maxX * geo.size.width + 12, geo.size.width - 280),
                                y: max(0, box.minY * geo.size.height))
                }
                if isWorking, let tapPoint {
                    ProgressView()
                        .offset(x: tapPoint.x * geo.size.width - 16, y: tapPoint.y * geo.size.height - 16)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { value in
                let p = CGPoint(x: value.location.x / geo.size.width, y: value.location.y / geo.size.height)
                Task { await identify(image, at: p) }
            })
        }
        .aspectRatio(aspect, contentMode: .fit)
    }

    private func identify(_ image: CGImage, at point: CGPoint) async {
        tapPoint = point
        isWorking = true
        errorText = nil
        defer { isWorking = false }
        do {
            result = try await ObjectRecognizer.shared.identify(in: image, at: point)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct InfoCard: View {
    let result: Identification

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let best = result.best {
                Text(best.label).font(.title2.bold())
                Text("\(Int(best.confidence * 100))% confident").font(.callout).foregroundStyle(.secondary)
                ForEach(result.guesses.dropFirst(), id: \.self) { guess in
                    Text("or \(guess.label) (\(Int(guess.confidence * 100))%)").font(.caption)
                }
                if let url = URL(string: "https://en.wikipedia.org/wiki/Special:Search?search=\(best.label.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                    Link("Learn more", destination: url).font(.callout)
                }
            } else {
                Text("Not sure what this is").font(.headline)
            }
            Text(String(format: "%@ · %.0f ms",
                        result.isolatedObject ? "Object isolated" : "Area around tap",
                        result.seconds * 1000))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(14)
        .glassBackgroundEffect()
    }
}
