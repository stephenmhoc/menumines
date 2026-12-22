import Foundation

/// A Beacons grid as the player has marked it.
struct BeaconsBoard: Codable, Equatable {
    static let size = BeaconsPuzzle.size

    /// Saved by number, so never change one.
    enum Mark: Int, Codable {
        case empty = 0
        /// The player's note that there's no beacon here.
        case ruledOut = 1
        case beacon = 2
    }

    let puzzle: BeaconsPuzzle
    /// Every cell's mark, a row at a time.
    private(set) var marks: [Mark]

    init(puzzle: BeaconsPuzzle) {
        self.puzzle = puzzle
        marks = [Mark](repeating: .empty, count: BeaconsPuzzle.cellCount)
    }

    init(seed: Int64) {
        self.init(puzzle: BeaconsPuzzle(seed: seed))
    }

    private enum CodingKeys: String, CodingKey {
        case puzzle, marks
    }

    /// Turns down a grid that isn't nine by nine, which would crash when it was drawn.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        puzzle = try container.decode(BeaconsPuzzle.self, forKey: .puzzle)
        marks = try container.decode([Mark].self, forKey: .marks)
        let isWhole = marks.count == BeaconsPuzzle.cellCount
            && puzzle.regions.count == BeaconsPuzzle.cellCount
            && puzzle.solution.count == Self.size
            && (puzzle.regions + puzzle.solution).allSatisfy((0..<Self.size).contains)
        guard isWhole else {
            throw DecodingError.dataCorruptedError(forKey: .marks, in: container, debugDescription: "Not a 9x9 grid")
        }
    }

    // MARK: - Reading

    static func contains(row: Int, col: Int) -> Bool {
        (0..<size).contains(row) && (0..<size).contains(col)
    }

    func mark(row: Int, col: Int) -> Mark {
        marks[row * Self.size + col]
    }

    var beaconCount: Int {
        marks.filter { $0 == .beacon }.count
    }

    private var beacons: [(row: Int, col: Int)] {
        marks.indices.filter { marks[$0] == .beacon }.map { ($0 / Self.size, $0 % Self.size) }
    }

    /// Whether two cells can't both have a beacon: the same row, column or region, or touching.
    private func clash(_ one: (row: Int, col: Int), _ other: (row: Int, col: Int)) -> Bool {
        guard one != other else { return false }
        return one.row == other.row
            || one.col == other.col
            || puzzle.region(row: one.row, col: one.col) == puzzle.region(row: other.row, col: other.col)
            || (abs(one.row - other.row) <= 1 && abs(one.col - other.col) <= 1)
    }

    /// Whether this cell has a beacon that breaks a rule with another. It goes by the rules
    /// alone, so it never says that a beacon is wrong for any other reason.
    func isClashing(row: Int, col: Int) -> Bool {
        mark(row: row, col: col) == .beacon && beacons.contains { clash($0, (row, col)) }
    }

    /// Whether a beacon already on the board rules this cell out, which the board shows so that
    /// nobody has to mark it by hand.
    func isCovered(row: Int, col: Int) -> Bool {
        mark(row: row, col: col) != .beacon && beacons.contains { clash($0, (row, col)) }
    }

    /// For every cell, whether some other cell's beacon rules it out. On a beacon that's a clash.
    /// All at once, for drawing the whole board.
    var ruledOutByBeacons: [Bool] {
        let beacons = beacons
        return marks.indices.map { index in
            beacons.contains { clash($0, (index / Self.size, index % Self.size)) }
        }
    }

    /// Whether every rule is met. The puzzle has one solution, so that's this one.
    var isSolved: Bool {
        beaconCount == Self.size && beacons.allSatisfy { !isClashing(row: $0.row, col: $0.col) }
    }

    // MARK: - Marking

    mutating func set(_ mark: Mark, row: Int, col: Int) {
        marks[row * Self.size + col] = mark
    }

    var hasMarks: Bool { marks.contains { $0 != .empty } }

    mutating func clear() {
        marks = [Mark](repeating: .empty, count: BeaconsPuzzle.cellCount)
    }

    /// Clears the player's marks and puts every beacon where it goes.
    mutating func showSolution() {
        clear()
        for (row, col) in puzzle.solution.enumerated() {
            set(.beacon, row: row, col: col)
        }
    }
}
