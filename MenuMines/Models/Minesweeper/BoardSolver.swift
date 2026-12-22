import Foundation

/// Works out what a perfect player could know from the open cells alone: the numbers and the
/// total number of mines, never where the mines really are.
///
/// It's exact, not a set of patterns: a cell counts as safe only if no arrangement of mines
/// that fits what's showing puts one there. Used after a loss, to say whether there was a safe
/// move, and to deal random boards that never need a guess.
///
/// It must not be used to change a daily board. Those are fixed by their seed in every version.
enum BoardSolver {
    /// Search steps before giving up. Real positions take a few hundred.
    private static let stepLimit = 200_000

    /// The covered cells that can't hold a mine, as `row * Board.cols + col`. Flags count as
    /// covered: they're the player's opinion.
    /// - Returns: Nil if the position is too tangled to settle, or contradicts itself.
    static func safeCells(in board: Board) -> Set<Int>? {
        Position(board).safeCells()
    }

    /// Whether the player can open some cell knowing it's safe. Nil if that can't be settled.
    static func hasSafeMove(in board: Board) -> Bool? {
        safeCells(in: board).map { !$0.isEmpty }
    }

    /// Whether the whole board can be cleared from a first click without ever guessing.
    static func isSolvable(_ board: Board, openingRow row: Int, col: Int) -> Bool {
        var board = board
        guard case .safe = board.reveal(row: row, col: col) else { return false }

        while board.hasCoveredSafeCell {
            guard let safe = safeCells(in: board), !safe.isEmpty else { return false }
            let coveredBefore = board.coveredCount
            for index in safe {
                _ = board.reveal(row: index / Board.cols, col: index % Board.cols)
            }
            // Only a flag in the way could stop a safe cell opening.
            guard board.coveredCount < coveredBefore else { return false }
        }
        return true
    }

    // MARK: - Position

    /// Cells that touch exactly the same numbers. Nothing on the board tells them apart, so
    /// they're counted together, which keeps the search small.
    private struct Group {
        var cells: [Int]
        var constraints: [Int]
    }

    /// The ways one connected set of groups can hold each number of mines.
    private struct Arrangements {
        /// Bit `n` is set if some arrangement uses exactly `n` mines.
        var totals = 0
        /// For each total, the groups that hold a mine in some arrangement with that total.
        var minedGroups: [Int: Set<Int>] = [:]
    }

    private struct Position {
        private var groups: [Group] = []
        /// Mines each number still needs from the covered cells round it.
        private var needed: [Int] = []
        /// Covered cells no open number touches.
        private var untouched: [Int] = []

        init(_ board: Board) {
            var constraintsByCell: [Int: [Int]] = [:]
            for row in 0..<Board.rows {
                for col in 0..<Board.cols {
                    guard case .revealed(let mines) = board.cells[row][col].state else { continue }
                    let covered = Board.neighbors(row: row, col: col).filter { !board.isRevealed($0.row, $0.col) }
                    guard !covered.isEmpty else { continue }
                    for cell in covered {
                        constraintsByCell[cell.row * Board.cols + cell.col, default: []].append(needed.count)
                    }
                    needed.append(mines)
                }
            }

            var cellsByConstraints: [[Int]: [Int]] = [:]
            for row in 0..<Board.rows {
                for col in 0..<Board.cols where !board.isRevealed(row, col) {
                    let index = row * Board.cols + col
                    if let constraints = constraintsByCell[index] {
                        cellsByConstraints[constraints, default: []].append(index)
                    } else {
                        untouched.append(index)
                    }
                }
            }
            groups = cellsByConstraints
                .map { Group(cells: $0.value, constraints: $0.key) }
                .sorted { $0.cells[0] < $1.cells[0] }
        }

        func safeCells() -> Set<Int>? {
            var regions: [Arrangements] = []
            for region in connectedRegions() {
                guard let arrangements = arrangements(of: region) else { return nil }
                regions.append(arrangements)
            }

            // Mines not next to a number have to fit in the cells no number touches.
            func fits(_ mines: Int) -> Bool {
                (0...untouched.count).contains(Board.mineCount - mines)
            }

            var mined = Set<Int>()
            for (index, region) in regions.enumerated() {
                let others = regions.enumerated().filter { $0.offset != index }.map(\.element.totals)
                let otherTotals = Self.sums(of: others)
                for (total, groups) in region.minedGroups
                where otherTotals.contains(where: { fits($0 + total) }) {
                    mined.formUnion(groups)
                }
            }

            let totals = Self.sums(of: regions.map(\.totals)).filter(fits)
            guard !totals.isEmpty else { return nil }

            var safe = Set(groups.indices.filter { !mined.contains($0) }.flatMap { groups[$0].cells })
            if totals.allSatisfy({ $0 == Board.mineCount }) {
                safe.formUnion(untouched)
            }
            return safe
        }

        /// Groups that share no number, directly or through others, can be worked out apart.
        private func connectedRegions() -> [[Int]] {
            var groupsByConstraint = [[Int]](repeating: [], count: needed.count)
            for (index, group) in groups.enumerated() {
                for constraint in group.constraints {
                    groupsByConstraint[constraint].append(index)
                }
            }

            var regions: [[Int]] = []
            var seen = Set<Int>()
            for start in groups.indices where seen.insert(start).inserted {
                var region = [start]
                var next = 0
                while next < region.count {
                    for constraint in groups[region[next]].constraints {
                        for neighbor in groupsByConstraint[constraint] where seen.insert(neighbor).inserted {
                            region.append(neighbor)
                        }
                    }
                    next += 1
                }
                regions.append(region)
            }
            return regions
        }

        /// Tries every number of mines in every group of a region.
        /// - Returns: Nil if it would take too long.
        private func arrangements(of region: [Int]) -> Arrangements? {
            var needed = needed
            var room = [Int](repeating: 0, count: needed.count)
            for index in region {
                for constraint in groups[index].constraints {
                    room[constraint] += groups[index].cells.count
                }
            }

            var found = Arrangements()
            var mined: [Int] = []
            var steps = 0

            func place(_ depth: Int, total: Int) -> Bool {
                steps += 1
                guard steps < BoardSolver.stepLimit else { return false }
                guard depth < region.count else {
                    found.totals |= 1 << total
                    found.minedGroups[total, default: []].formUnion(mined)
                    return true
                }

                let index = region[depth]
                let group = groups[index]
                for constraint in group.constraints { room[constraint] -= group.cells.count }
                defer { for constraint in group.constraints { room[constraint] += group.cells.count } }

                let most = min(group.cells.count, Board.mineCount - total)
                for mines in 0...most {
                    let isPossible = group.constraints.allSatisfy {
                        (0...room[$0]).contains(needed[$0] - mines)
                    }
                    guard isPossible else { continue }

                    for constraint in group.constraints { needed[constraint] -= mines }
                    if mines > 0 { mined.append(index) }
                    let finished = place(depth + 1, total: total + mines)
                    if mines > 0 { mined.removeLast() }
                    for constraint in group.constraints { needed[constraint] += mines }
                    guard finished else { return false }
                }
                return true
            }

            return place(0, total: 0) ? found : nil
        }

        /// Every total that picking one from each set of totals can come to.
        private static func sums(of totals: [Int]) -> [Int] {
            let reachable = totals.reduce(1) { sums, totals in
                (0...Board.mineCount).reduce(0) { result, mines in
                    totals & (1 << mines) == 0 ? result : result | (sums << mines)
                }
            }
            return (0...Board.mineCount).filter { reachable & (1 << $0) != 0 }
        }
    }
}

private extension Board {
    func isRevealed(_ row: Int, _ col: Int) -> Bool {
        if case .revealed = cells[row][col].state { return true }
        return false
    }

    var coveredCount: Int {
        cells.joined().filter { if case .revealed = $0.state { false } else { true } }.count
    }

    var hasCoveredSafeCell: Bool {
        cells.joined().contains { cell in
            if case .revealed = cell.state { return false }
            return !cell.hasMine
        }
    }

    static func neighbors(row: Int, col: Int) -> [(row: Int, col: Int)] {
        (max(row - 1, 0)...min(row + 1, rows - 1)).flatMap { neighborRow in
            (max(col - 1, 0)...min(col + 1, cols - 1)).compactMap { neighborCol in
                neighborRow == row && neighborCol == col ? nil : (neighborRow, neighborCol)
            }
        }
    }
}
