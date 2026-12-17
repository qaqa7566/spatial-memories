import Foundation
import CoreGraphics

/// One photo or video, either from the user's Photos library or a generated demo photo.
struct PhotoItem: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        case photos(localIdentifier: String)
        case demo(seed: Int)
        case remoteVideo(URL)
    }

    let id: String
    let source: Source
    let date: Date
    /// A readable place name, or "Unknown place" when the photo has no location.
    let place: String
    let isVideo: Bool
    let pixelWidth: Int
    let pixelHeight: Int

    var aspectRatio: CGFloat {
        pixelHeight == 0 ? 0.75 : CGFloat(pixelHeight) / CGFloat(pixelWidth)
    }

    /// Key used to group photos on the wall.
    func groupKey(_ mode: GroupingMode) -> String {
        switch mode {
        case .date: return Self.monthFormatter.string(from: date)
        case .place: return place
        }
    }

    static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM yyyy"
        return f
    }()
}
