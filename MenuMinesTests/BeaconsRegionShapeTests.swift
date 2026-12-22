import SwiftUI
import Testing
@testable import MenuMines

/// The outlines drawn around Beacons' regions.
@Suite("Beacons region outlines")
struct BeaconsRegionShapeTests {
    private static let step: CGFloat = 20
    private static let rect = CGRect(x: 0, y: 0, width: step * 9, height: step * 9)

    private func path(_ regions: [Int], _ region: Int) -> Path {
        BeaconsRegionShape(regions: regions, region: region, inset: 1, cornerRadius: 5).path(in: Self.rect)
    }

    private func center(_ index: Int) -> CGPoint {
        CGPoint(x: (CGFloat(index % 9) + 0.5) * Self.step, y: (CGFloat(index / 9) + 0.5) * Self.step)
    }

    /// Whether each point is painted when the outline is filled, as the board fills it. Drawn rather
    /// than asked of `Path.contains`, which on macOS 26 can be wrong about a point level with where
    /// an outline begins.
    private func painted(_ path: Path) throws -> (CGPoint) -> Bool {
        let scale = 4, side = Int(Self.rect.width) * scale
        let context = try #require(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        // Rows are stored from the top, and the path's y runs down.
        context.translateBy(x: 0, y: CGFloat(side))
        context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        context.setFillColor(gray: 1, alpha: 1)
        context.addPath(path.cgPath)
        context.fillPath(using: .winding)
        let data = try #require(context.data)
        let pixels = [UInt8](UnsafeRawBufferPointer(start: data, count: side * side))
        return { point in pixels[Int(point.y) * scale * side + Int(point.x) * scale] > 127 }
    }

    /// Every region's outline paints the middles of its own cells and of nobody else's, and the
    /// middles of the lines between two of its cells, so that it's drawn as one piece.
    private func expectFits(_ regions: [Int], _ comment: Comment) throws {
        for region in Set(regions) {
            let isPainted = try painted(path(regions, region))
            for index in regions.indices {
                #expect(isPainted(center(index)) == (regions[index] == region), comment)
                for next in [index % 9 < 8 ? index + 1 : nil, index + 9 < 81 ? index + 9 : nil].compactMap({ $0 }) {
                    let one = center(index), other = center(next)
                    let line = CGPoint(x: (one.x + other.x) / 2, y: (one.y + other.y) / 2)
                    #expect(isPainted(line) == (regions[index] == region && regions[next] == region), comment)
                }
            }
        }
    }

    @Test("Outlines hold their own cells and no others, on real puzzles")
    func realPuzzles() throws {
        for seed: Int64 in 20_261_222..<20_261_242 {
            try expectFits(BeaconsPuzzle(seed: seed).regions, "\(seed)")
        }
    }

    @Test("A region with a hole, and cells that touch by a corner alone")
    func awkwardShapes() throws {
        var ring = [Int](repeating: 0, count: 81)
        ring[40] = 1
        try expectFits(ring, "ring")

        // Region 1 goes round a corner and comes back to touch itself: cells 30 and 40.
        var pinched = [Int](repeating: 0, count: 81)
        for index in [30, 29, 38, 47, 48, 49, 40] { pinched[index] = 1 }
        try expectFits(pinched, "pinched")
        // And two holes in region 0 that touch in the same way.
        var holes = [Int](repeating: 0, count: 81)
        holes[30] = 1
        holes[40] = 2
        try expectFits(holes, "holes")
    }

    @Test("Corners are rounded")
    func roundedCorners() {
        let path = path([Int](repeating: 0, count: 81), 0)
        #expect(!path.contains(CGPoint(x: 1.5, y: 1.5)))
        #expect(path.contains(CGPoint(x: 1.5, y: 90)))
        #expect(path.boundingRect.insetBy(dx: -1, dy: -1).equalTo(Self.rect))
    }
}
