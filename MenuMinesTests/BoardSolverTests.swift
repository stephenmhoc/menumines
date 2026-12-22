import Foundation
import Testing
@testable import MenuMines

@Suite("Board solver")
struct BoardSolverTests {
    private func board(mines: Set<Int>) -> Board {
        Board(cells: (0..<Board.rows).map { row in
            (0..<Board.cols).map { Cell(state: .hidden, hasMine: mines.contains(row * Board.cols + $0)) }
        })
    }

    private func random(_ seed: Int64) -> Board { Board(seed: -seed) }

    /// Checked against the mines themselves, over many real positions: a cell called safe never
    /// holds one.
    @Test("Never calls a mine safe")
    func soundness() {
        for seed in Int64(1)...150 {
            var board = Board(dailySeed: seed)
            let opening = Board.openingCell(forSeed: seed)
            _ = board.reveal(row: opening.row, col: opening.col)
            while let safe = BoardSolver.safeCells(in: board), let next = safe.min() {
                for cell in safe {
                    #expect(!board.cells[cell / Board.cols][cell % Board.cols].hasMine, "seed \(seed), cell \(cell)")
                }
                _ = board.reveal(row: next / Board.cols, col: next % Board.cols)
            }
        }
    }

    /// A ring of mines round the middle cell, which no open number touches. Only the total of
    /// twelve says that it's safe.
    @Test("Uses the total number of mines")
    func usesMineTotal() {
        let mines: Set<Int> = [30, 31, 32, 39, 41, 48, 49, 50, 0, 8, 72, 80]
        #expect(BoardSolver.safeCells(in: opened(mines: mines, except: [40])) == [40])
    }

    /// Two covered cells in a corner, walled in by two mines, with one mine between them. Every
    /// number that touches one touches the other, so it's even odds.
    @Test("Knows a guess when it sees one")
    func recognisesAGuess() {
        let mines: Set<Int> = [0, 18, 19, 40, 42, 44, 58, 60, 62, 76, 78, 80]
        #expect(BoardSolver.safeCells(in: opened(mines: mines, except: [9])) == [])
    }

    /// A board with every safe cell open but the ones given.
    private func opened(mines: Set<Int>, except covered: Set<Int>) -> Board {
        Board(cells: (0..<Board.rows).map { row in
            (0..<Board.cols).map { col in
                let index = row * Board.cols + col
                let isCovered = mines.contains(index) || covered.contains(index)
                let count = board(mines: mines).adjacentMineCount(row: row, col: col)
                return Cell(state: isCovered ? .hidden : .revealed(adjacentMines: count), hasMine: mines.contains(index))
            }
        })
    }

    @Test("A covered board has no move that's known to be safe")
    func coveredBoard() {
        #expect(BoardSolver.hasSafeMove(in: random(5)) == false)
    }

    @Test("Flags don't sway it")
    func ignoresFlags() {
        let seed: Int64 = 2026_07_25
        var board = Board(dailySeed: seed)
        let opening = Board.openingCell(forSeed: seed)
        _ = board.reveal(row: opening.row, col: opening.col)
        let safe = BoardSolver.safeCells(in: board)
        for cell in safe ?? [] {
            board.toggleFlag(row: cell / Board.cols, col: cell % Board.cols)
        }
        #expect(BoardSolver.safeCells(in: board) == safe)
    }

    @Test("A random board never needs a guess, wherever it's opened, and keeps its mines and flags")
    func randomBoardsAreSolvable() {
        for seed in Int64(1)...60 {
            let row = Int(seed) % Board.rows, col = Int(seed * 7) % Board.cols
            var board = random(seed)
            let flag = (row: (row + 4) % Board.rows, col: (col + 4) % Board.cols)
            board.toggleFlag(row: flag.row, col: flag.col)
            board.dealForOpening(row: row, col: col, seed: -seed)

            #expect(board.cells.joined().filter(\.hasMine).count == Board.mineCount)
            #expect(board.adjacentMineCount(row: row, col: col) == 0)
            #expect(board.cells[flag.row][flag.col].state == .flagged)
            board.toggleFlag(row: flag.row, col: flag.col)
            #expect(BoardSolver.isSolvable(board, openingRow: row, col: col), "seed \(seed)")
        }
    }

    /// The solver must never leak into the daily: these boards are the same in every version.
    @Test("Daily boards are exactly what they've always been")
    func dailyBoardsAreFrozen() {
        func mines(_ seed: Int64) -> [Int] {
            Board(dailySeed: seed).cells.joined().enumerated().filter(\.element.hasMine).map(\.offset)
        }
        #expect(mines(2026_01_31) == FrozenBoards.launchDay)
        #expect(mines(2026_12_26) == FrozenBoards.needsGuess)
        let opening = Board.openingCell(forSeed: 2026_12_26)
        #expect(!BoardSolver.isSolvable(Board(dailySeed: 2026_12_26), openingRow: opening.row, col: opening.col))
    }
}

/// Mines of two daily boards, taken from version 1.0.28's generator.
private enum FrozenBoards {
    static let launchDay = [8, 13, 20, 21, 27, 41, 48, 57, 60, 70, 75, 79]
    /// A day that can't be finished without a guess. It stays that way.
    static let needsGuess = [0, 8, 13, 15, 20, 25, 31, 35, 60, 62, 76, 79]
}
