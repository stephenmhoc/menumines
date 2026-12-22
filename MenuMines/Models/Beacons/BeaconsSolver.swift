import Foundation

/// Solves a Beacons grid from its regions alone.
///
/// The generator deals by this, so it decides what a day's puzzle is as much as the generator
/// does. Never change what either answer is, or the order solutions are looked for in, once it has
/// shipped: a rule added here would give people on different versions different puzzles. Anything
/// that needs a cleverer solver, such as hints, needs one of its own.
struct BeaconsSolver {
    private typealias Mask = UInt16
    private static let size = BeaconsPuzzle.size
    private static let full: Mask = (1 << 9) - 1

    private let regions: [Int]
    /// `cells[region][row]` has a bit for each of the region's columns in that row.
    private let cells: [[Mask]]

    init(regions: [Int]) {
        self.regions = regions
        var cells = [[Mask]](repeating: [Mask](repeating: 0, count: Self.size), count: Self.size)
        for row in 0..<Self.size {
            for column in 0..<Self.size { cells[regions[row * Self.size + column]][row] |= 1 << column }
        }
        self.cells = cells
    }

    /// A solution that isn't the one given, if there is one.
    func solution(otherThan known: [Int]) -> [Int]? {
        var columns: [Int] = []
        func place(_ usedColumns: Mask, _ usedRegions: Mask) -> Bool {
            let row = columns.count
            guard row < Self.size else { return columns != known }
            var open = Self.full & ~usedColumns
            if let above = columns.last { open &= ~Self.reach(of: above) }
            while open != 0 {
                let column = open.trailingZeroBitCount
                open &= open - 1
                let region: Mask = 1 << regions[row * Self.size + column]
                guard usedRegions & region == 0 else { continue }
                columns.append(column)
                if place(usedColumns | 1 << column, usedRegions | region) { return true }
                columns.removeLast()
            }
            return false
        }
        return place(0, 0) ? columns : nil
    }

    /// How many times a person has to stop and rule cells out to finish the grid, or nil if
    /// reasoning alone won't do it. More is harder.
    ///
    /// It goes by what a person can do with nothing tried and taken back:
    /// the only cell left for a row, column or region; a cell that would leave another with none;
    /// and up to three regions that share as many rows or columns, which keeps the rest out.
    var reasoningSteps: Int? {
        var open = [Mask](repeating: Self.full, count: Self.size)
        var placed = 0, steps = 0
        var doneRows: Mask = 0, doneColumns: Mask = 0, doneRegions: Mask = 0

        func put(_ row: Int, _ column: Int, in grid: inout [Mask]) {
            grid[row] = 0
            for other in 0..<Self.size where other != row {
                grid[other] &= ~(1 << column)
                grid[other] &= ~cells[regions[row * Self.size + column]][other]
            }
            if row > 0 { grid[row - 1] &= ~Self.reach(of: column) }
            if row < Self.size - 1 { grid[row + 1] &= ~Self.reach(of: column) }
        }

        func leavesNone(_ grid: [Mask], row: Int, column: Int) -> Bool {
            let region = regions[row * Self.size + column]
            var columns: Mask = 0
            for other in 0..<Self.size {
                if doneRows & (1 << other) == 0, other != row, grid[other] == 0 { return true }
                columns |= grid[other]
            }
            if (columns | doneColumns | 1 << column) != Self.full { return true }
            for other in 0..<Self.size where other != region && doneRegions & (1 << other) == 0 {
                if (0..<Self.size).allSatisfy({ grid[$0] & cells[other][$0] == 0 }) { return true }
            }
            return false
        }

        func settle(_ row: Int, _ column: Int) {
            put(row, column, in: &open)
            doneRows |= 1 << row
            doneColumns |= 1 << column
            doneRegions |= 1 << regions[row * Self.size + column]
            placed += 1
        }

        /// The only open cell of a row, column or region.
        func onlyCell() -> (Int, Int)? {
            for row in 0..<Self.size where open[row].nonzeroBitCount == 1 {
                return (row, open[row].trailingZeroBitCount)
            }
            for column in 0..<Self.size {
                let rows = (0..<Self.size).filter { open[$0] & (1 << column) != 0 }
                if rows.count == 1 { return (rows[0], column) }
            }
            for region in 0..<Self.size {
                var count = 0, found = (0, 0)
                for row in 0..<Self.size {
                    let here = open[row] & cells[region][row]
                    count += here.nonzeroBitCount
                    if here != 0 { found = (row, here.trailingZeroBitCount) }
                }
                if count == 1 { return found }
            }
            return nil
        }

        func ruleOut() -> Bool {
            var changed = false
            for row in 0..<Self.size {
                for column in 0..<Self.size where open[row] & (1 << column) != 0 {
                    var next = open
                    put(row, column, in: &next)
                    if leavesNone(next, row: row, column: column) {
                        open[row] &= ~(1 << column)
                        changed = true
                    }
                }
            }
            return changed || ruleOutBySharing()
        }

        /// `count` regions that fit in `count` rows (or columns) fill them.
        func ruleOutBySharing() -> Bool {
            let left = (0..<Self.size).filter { doneRegions & (1 << $0) == 0 }
            var rowsOf = [Mask](repeating: 0, count: Self.size)
            var columnsOf = rowsOf
            for region in left {
                for row in 0..<Self.size {
                    let here = open[row] & cells[region][row]
                    if here != 0 { rowsOf[region] |= 1 << row }
                    columnsOf[region] |= here
                }
            }
            for group in Self.groups(of: left) {
                let rows = group.reduce(Mask(0)) { $0 | rowsOf[$1] }
                let columns = group.reduce(Mask(0)) { $0 | columnsOf[$1] }
                var changed = false
                for row in 0..<Self.size {
                    let own = group.reduce(Mask(0)) { $0 | cells[$1][row] }
                    var out: Mask = 0
                    if rows.nonzeroBitCount == group.count, rows & (1 << row) != 0 { out |= ~own }
                    if columns.nonzeroBitCount == group.count { out |= columns & ~own }
                    if open[row] & out != 0 {
                        open[row] &= ~out
                        changed = true
                    }
                }
                if changed { return true }
            }
            return false
        }

        while placed < Self.size {
            if let cell = onlyCell() {
                settle(cell.0, cell.1)
            } else if ruleOut() {
                steps += 1
            } else {
                return nil
            }
        }
        return steps
    }

    /// A column and those beside it, which a beacon keeps clear in the next row.
    private static func reach(of column: Int) -> Mask {
        let bit: Mask = 1 << column
        return (bit | bit << 1 | bit >> 1) & full
    }

    /// Every pair, then every three.
    private static func groups(of regions: [Int]) -> [[Int]] {
        var pairs: [[Int]] = [], triples: [[Int]] = []
        for (i, a) in regions.enumerated() {
            for (j, b) in regions.enumerated().dropFirst(i + 1) {
                pairs.append([a, b])
                for c in regions.dropFirst(j + 1) { triples.append([a, b, c]) }
            }
        }
        return pairs + triples
    }
}
