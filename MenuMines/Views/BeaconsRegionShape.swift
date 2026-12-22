import SwiftUI

/// The outline of one Beacons region: its cells as a single shape, a little inside their edges
/// so that neighbours stand apart, with every corner rounded.
struct BeaconsRegionShape: Shape {
    let regions: [Int]
    let region: Int
    /// How far inside the cells' edges the outline runs.
    var inset: CGFloat
    var cornerRadius: CGFloat

    private static let size = BeaconsPuzzle.size

    /// Which way an edge runs. Outlines go clockwise, so the region is always on the right.
    private enum Heading: Int {
        case right, down, left, up

        var vector: CGVector {
            switch self {
            case .right: CGVector(dx: 1, dy: 0)
            case .down: CGVector(dx: 0, dy: 1)
            case .left: CGVector(dx: -1, dy: 0)
            case .up: CGVector(dx: 0, dy: -1)
            }
        }

        var turnedRight: Heading { Heading(rawValue: (rawValue + 1) % 4) ?? .right }
    }

    /// A corner of the grid, counted in cells.
    private struct Corner: Hashable {
        var x: Int
        var y: Int
    }

    func path(in rect: CGRect) -> Path {
        let step = rect.width / CGFloat(Self.size)
        var path = Path()
        for loop in loops() {
            let points = loop.map { corner, arriving, leaving in
                // In from both of the edges that meet here.
                let one = arriving.turnedRight.vector, other = leaving.turnedRight.vector
                return CGPoint(
                    x: rect.minX + CGFloat(corner.x) * step + (one.dx + other.dx) * inset,
                    y: rect.minY + CGFloat(corner.y) * step + (one.dy + other.dy) * inset
                )
            }
            guard let first = points.first, let last = points.last else { continue }
            // Begun halfway along an edge, so that every corner is an arc between two lines.
            path.move(to: CGPoint(x: (last.x + first.x) / 2, y: (last.y + first.y) / 2))
            for (index, point) in points.enumerated() {
                path.addArc(
                    tangent1End: point, tangent2End: points[(index + 1) % points.count], radius: cornerRadius
                )
            }
            path.closeSubpath()
        }
        return path
    }

    private func contains(_ row: Int, _ col: Int) -> Bool {
        BeaconsBoard.contains(row: row, col: col) && regions[row * Self.size + col] == region
    }

    /// The corners of each outline in order, with the headings that meet there. A region has one
    /// outline, and one more for every hole in it.
    private func loops() -> [[(Corner, arriving: Heading, leaving: Heading)]] {
        var edges: [Corner: [Heading]] = [:]
        var starts: [Corner] = []
        func add(_ x: Int, _ y: Int, _ heading: Heading) {
            edges[Corner(x: x, y: y), default: []].append(heading)
            starts.append(Corner(x: x, y: y))
        }
        for row in 0..<Self.size {
            for col in 0..<Self.size where contains(row, col) {
                if !contains(row - 1, col) { add(col, row, .right) }
                if !contains(row, col + 1) { add(col + 1, row, .down) }
                if !contains(row + 1, col) { add(col + 1, row + 1, .left) }
                if !contains(row, col - 1) { add(col, row + 1, .up) }
            }
        }

        var loops: [[(Corner, arriving: Heading, leaving: Heading)]] = []
        for start in starts {
            guard let first = edges[start]?.popLast() else { continue }
            var loop: [(Corner, arriving: Heading, leaving: Heading)] = []
            var corner = start, heading = first
            while true {
                corner.x += Int(heading.vector.dx)
                corner.y += Int(heading.vector.dy)
                if corner == start, edges[corner, default: []].isEmpty {
                    if heading != first { loop.append((corner, heading, first)) }
                    break
                }
                // Two of the region's cells can touch by a corner alone. Turning right there goes
                // round the one, rather than across to the other.
                let choices = edges[corner, default: []]
                guard let next = choices.first(where: { $0 == heading.turnedRight }) ?? choices.first else { break }
                edges[corner]?.removeAll { $0 == next }
                if next != heading { loop.append((corner, heading, next)) }
                heading = next
            }
            loops.append(loop)
        }
        return loops
    }
}
