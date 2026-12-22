import Foundation
import Testing
@testable import MenuMines

@Suite("Beacons puzzle")
struct BeaconsPuzzleTests {
    @Test("Every puzzle has one solution, meets the rules, and can be reasoned out")
    func puzzlesAreSound() {
        for seed in Int64(2026_12_22)...2026_12_31 {
            let puzzle = BeaconsPuzzle(seed: seed)
            #expect(Set(puzzle.solution).count == 9)
            #expect(zip(puzzle.solution, puzzle.solution.dropFirst()).allSatisfy { abs($0 - $1) > 1 })
            let beaconRegions = puzzle.solution.enumerated().map { puzzle.region(row: $0.offset, col: $0.element) }
            #expect(Set(beaconRegions).count == 9)

            let solver = BeaconsSolver(regions: puzzle.regions)
            #expect(solver.solution(otherThan: puzzle.solution) == nil, "seed \(seed)")
            #expect(solver.solution(otherThan: []) == puzzle.solution)
            #expect(solver.reasoningSteps != nil)

            let sizes = Dictionary(grouping: puzzle.regions) { $0 }.mapValues(\.count)
            #expect(sizes.count == 9 && sizes.values.allSatisfy { (2...18).contains($0) })
            #expect(sizes.values.filter { $0 == 2 }.count <= 2)
            #expect((0..<9).allSatisfy { isConnected($0, in: puzzle.regions) })
        }
    }

    private func isConnected(_ region: Int, in regions: [Int]) -> Bool {
        let cells = Set(regions.indices.filter { regions[$0] == region })
        guard let first = cells.first else { return false }
        var reached: Set = [first], edge = [first]
        while let cell = edge.popLast() {
            for step in [-9, 9, -1, 1] where step.magnitude == 9 || (cell % 9 + step >= 0 && cell % 9 + step < 9) {
                if cells.contains(cell + step), reached.insert(cell + step).inserted { edge.append(cell + step) }
            }
        }
        return reached == cells
    }

    /// A region's number picks its color and is read out by VoiceOver, so it mustn't say where
    /// the beacon is.
    @Test("Regions are numbered by where they are, not by their beacon's row")
    func numbersGiveNothingAway() {
        for seed in Int64(2026_12_22)...2026_12_31 {
            let puzzle = BeaconsPuzzle(seed: seed)
            var seen: [Int] = []
            for region in puzzle.regions where !seen.contains(region) { seen.append(region) }
            #expect(seen == Array(0..<9))
        }
    }

    /// The same for everyone, in every version. If this fails, the generator has changed, and
    /// people on different versions would get different puzzles for the same day.
    @Test("A day's puzzle never changes")
    func puzzlesAreFrozen() {
        for (seed, frozen) in FrozenPuzzles.bySeed {
            let puzzle = BeaconsPuzzle(seed: seed)
            #expect(puzzle.solution.map(String.init).joined() == frozen.solution)
            #expect(puzzle.regions.map(String.init).joined() == frozen.regions)
        }
    }

    /// A small change to the solver could leave the few puzzles above alone and still change others.
    @Test("Nor does a run of them")
    func runOfPuzzlesIsFrozen() {
        var digest: UInt64 = 0xCBF2_9CE4_8422_2325
        for day in Int64(1)...40 {
            let puzzle = BeaconsPuzzle(seed: day)
            for value in puzzle.regions + puzzle.solution {
                digest = (digest ^ UInt64(value)) &* 0x100_0000_01B3
            }
        }
        #expect(digest == FrozenPuzzles.digest)
    }

    @Test("Can't be reasoned out without knowing the regions")
    func featurelessGrid() {
        // Regions that are just the rows say nothing, so there are many solutions.
        let regions = (0..<81).map { $0 / 9 }
        #expect(BeaconsSolver(regions: regions).solution(otherThan: [0, 2, 4, 6, 8, 1, 3, 5, 7]) != nil)
        #expect(BeaconsSolver(regions: regions).reasoningSteps == nil)
    }
}

@Suite("Beacons board")
struct BeaconsBoardTests {
    private func solved() -> BeaconsBoard {
        var board = BeaconsBoard(seed: 7)
        board.showSolution()
        return board
    }

    @Test("Solved with every beacon in place, and not before")
    func solving() {
        var board = solved()
        #expect(board.isSolved)
        let last = board.puzzle.solution[8]
        board.set(.empty, row: 8, col: last)
        #expect(!board.isSolved)
        board.set(.beacon, row: 8, col: (last + 4) % 9)
        #expect(board.beaconCount == 9 && !board.isSolved)
        #expect(board.isClashing(row: 8, col: (last + 4) % 9), "Two in a column")
    }

    @Test("A beacon rules out its row, column, region and the cells it touches")
    func covering() {
        var board = BeaconsBoard(seed: 7)
        board.set(.beacon, row: 4, col: 4)
        let region = board.puzzle.region(row: 4, col: 4)
        for row in 0..<9 {
            for col in 0..<9 where (row, col) != (4, 4) {
                let expected = row == 4 || col == 4 || board.puzzle.region(row: row, col: col) == region
                    || (abs(row - 4) <= 1 && abs(col - 4) <= 1)
                #expect(board.isCovered(row: row, col: col) == expected)
            }
        }
        #expect(!board.isCovered(row: 4, col: 4) && !board.isClashing(row: 4, col: 4))
        board.set(.beacon, row: 5, col: 5)
        #expect(board.isClashing(row: 4, col: 4) && board.isClashing(row: 5, col: 5))
    }

    @Test("Survives being saved, and turns down a damaged grid")
    func coding() throws {
        var board = BeaconsBoard(seed: 7)
        board.set(.ruledOut, row: 1, col: 2)
        let data = try JSONEncoder().encode(board)
        #expect(try JSONDecoder().decode(BeaconsBoard.self, from: data) == board)

        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["marks"] = [0, 1]
        let damaged = try JSONSerialization.data(withJSONObject: json)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(BeaconsBoard.self, from: damaged) }
    }
}

/// Taken when the generator was written. Never update these to make the test pass.
private enum FrozenPuzzles {
    static let bySeed: [Int64: (solution: String, regions: String)] = [
        20261222: (
            "684207351",
            "000111111002311114002331114002221155000665555766668855777688885777888785777777788"
        ),
        20261223: (
            "316820475",
            "000111111000011111000211341000222344022222224555226244555566777555667788555567777"
        ),
        20270704: (
            "150642738",
            "011222233000452233000452233000456633444455537884445337888844337888844737888887777"
        ),
        -1234567890123: (
            "205714836",
            "001112222000011122000112222003122455333124455333344667333446667333886667333666666"
        )
    ]
    static let digest: UInt64 = 3064960176758523039
}
