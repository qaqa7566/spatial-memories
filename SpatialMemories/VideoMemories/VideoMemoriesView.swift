import SwiftUI
import AVKit

/// 4. Video memories: plays short videos on a floating panel with AVKit.
/// Every window in visionOS floats in your space; this one can be moved and resized freely.
struct VideoMemoriesView: View {
    let videoID: String?
    @Environment(AppModel.self) private var model

    @State private var player = AVPlayer()
    @State private var selectedID: String?
    @State private var message: String?

    var body: some View {
        NavigationSplitView {
            List(model.library.videos, selection: $selectedID) { video in
                VStack(alignment: .leading) {
                    Text(video.date, style: .date)
                    Text(video.place).font(.caption).foregroundStyle(.secondary)
                }
                .tag(video.id)
            }
            .navigationTitle("Video memories")
        } detail: {
            ZStack {
                VideoPlayer(player: player)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                if let message { Text(message).padding().glassBackgroundEffect() }
            }
            .padding()
        }
        .onAppear { selectedID = videoID ?? model.library.videos.first?.id }
        .task(id: selectedID) { await play(selectedID) }
        .onDisappear { player.pause() }
    }

    private func play(_ id: String?) async {
        guard let item = model.library.item(id: id) else { return }
        message = "Loading…"
        guard let playerItem = await model.library.playerItem(for: item) else {
            message = "Couldn't load this video"
            return
        }
        message = nil
        player.replaceCurrentItem(with: playerItem)
        player.play()
    }
}
