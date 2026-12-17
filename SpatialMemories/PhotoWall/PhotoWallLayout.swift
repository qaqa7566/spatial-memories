import Foundation
import RealityKit
import simd

/// Arranges photos in columns on an arc around the viewer: one column per group
/// (a month or a place), newest group straight ahead.
struct PhotoWallLayout {
    struct Slot {
        let item: PhotoItem
        let position: SIMD3<Float>
        let orientation: simd_quatf
        let size: SIMD2<Float>
    }

    struct GroupHeader {
        let title: String
        let position: SIMD3<Float>
        let orientation: simd_quatf
    }

    var radius: Float = 2.2          // meters from the viewer
    var photoWidth: Float = 0.32     // meters
    var columnGap: Float = 0.08
    var rowGap: Float = 0.05
    var topHeight: Float = 1.85      // height of the first row (eye level is about 1.5 m)
    var maxRows = 5

    func layout(_ items: [PhotoItem], by mode: GroupingMode) -> (slots: [Slot], headers: [GroupHeader]) {
        // Keep group order stable: groups ordered by their newest photo
        var groups: [(key: String, items: [PhotoItem])] = []
        for item in items.sorted(by: { $0.date > $1.date }) {
            let key = item.groupKey(mode)
            if let i = groups.firstIndex(where: { $0.key == key }) {
                groups[i].items.append(item)
            } else {
                groups.append((key, [item]))
            }
        }

        // Split long groups into several columns
        var columns: [(title: String?, items: [PhotoItem])] = []
        for group in groups {
            for (n, start) in stride(from: 0, to: group.items.count, by: maxRows).enumerated() {
                let chunk = Array(group.items[start..<min(start + maxRows, group.items.count)])
                columns.append((n == 0 ? group.key : nil, chunk))
            }
        }

        // Angle per column so neighbouring columns don't overlap
        let step = (photoWidth + columnGap) / radius
        let firstAngle = -step * Float(columns.count - 1) / 2

        var slots: [Slot] = []
        var headers: [GroupHeader] = []
        for (c, column) in columns.enumerated() {
            let angle = firstAngle + step * Float(c)
            // Plane faces +Z; turn it so it faces the viewer standing at the origin
            let orientation = simd_quatf(angle: -angle, axis: [0, 1, 0])
            let x = radius * sin(angle)
            let z = -radius * cos(angle)

            if let title = column.title {
                headers.append(GroupHeader(title: title, position: [x, topHeight + 0.22, z], orientation: orientation))
            }
            var y = topHeight
            for item in column.items {
                let h = photoWidth * Float(item.aspectRatio)
                slots.append(Slot(item: item, position: [x, y - h / 2, z], orientation: orientation, size: [photoWidth, h]))
                y -= h + rowGap
            }
        }
        return (slots, headers)
    }
}
