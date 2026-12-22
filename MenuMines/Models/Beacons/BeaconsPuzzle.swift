import Foundation

/// A Beacons puzzle: nine regions on a nine by nine grid, and the one way to put a beacon in
/// each so that every row, column and region has exactly one and no two touch, even at a corner.
struct BeaconsPuzzle: Codable, Equatable {
    static let size = 9
    static let cellCount = size * size

    /// The region of each cell, from 0 to 8, a row at a time.
    let regions: [Int]
    /// The column of each row's beacon.
    let solution: [Int]

    func region(row: Int, col: Int) -> Int { regions[row * Self.size + col] }
}

// MARK: - Dealing

extension BeaconsPuzzle {
    /// The puzzle for a seed, the same on every Mac and in every version.
    ///
    /// Never change what this returns once it has shipped, which means nothing in this file or in
    /// `BeaconsSolver`: a day's puzzle is meant to be the same for everyone, and
    /// `BeaconsPuzzleTests` holds some of them to it. It uses its own random numbers, and nothing
    /// whose order isn't fixed, such as a set's.
    init(seed: Int64) {
        var random = SplitMix64(seed: UInt64(bitPattern: seed))
        while true {
            let solution = Self.randomSolution(using: &random)
            if let regions = Self.regions(for: solution, using: &random) {
                self = BeaconsPuzzle(regions: regions, solution: solution).turned(random.next(below: 8))
                return
            }
        }
    }

    /// The puzzle turned or mirrored, one of eight ways. The steps that make one lean on some
    /// corners more than others, and a player would come to know which.
    private func turned(_ way: Int) -> BeaconsPuzzle {
        let last = Self.size - 1
        func place(_ row: Int, _ col: Int) -> (row: Int, col: Int) {
            let row = way & 1 == 0 ? row : last - row
            let col = way & 2 == 0 ? col : last - col
            return way & 4 == 0 ? (row, col) : (col, row)
        }
        var regions = self.regions, solution = self.solution
        for row in 0..<Self.size {
            for col in 0..<Self.size {
                let to = place(row, col)
                regions[to.row * Self.size + to.col] = region(row: row, col: col)
            }
            let beacon = place(row, self.solution[row])
            solution[beacon.row] = beacon.col
        }
        return BeaconsPuzzle(regions: Self.numberedInReadingOrder(regions), solution: solution)
    }

    /// Renumbers the regions by where each first appears. Until then a region has the number of
    /// its beacon's row, and its color or its name would give the row away.
    private static func numberedInReadingOrder(_ regions: [Int]) -> [Int] {
        var order: [Int] = []
        for region in regions where !order.contains(region) { order.append(region) }
        return regions.map { order.firstIndex(of: $0) ?? 0 }
    }

    /// The most cells a region has. Any bigger and it's left over space, not a clue.
    private static let largestRegion = 18
    /// A region of one cell gives its beacon away.
    private static let smallestRegion = 2
    /// The least reasoning a puzzle takes. With less, it's over before it starts.
    private static let fewestSteps = 3

    /// The cells above, left, right and below each cell.
    private static let sides: [[Int]] = (0..<cellCount).map { cell in
        let row = cell / size, col = cell % size
        return [(row - 1, col), (row, col - 1), (row, col + 1), (row + 1, col)]
            .filter { (0..<size).contains($0.0) && (0..<size).contains($0.1) }
            .map { $0.0 * size + $0.1 }
    }

    /// One beacon a row, no two in a column, and none touching the one in the row above.
    private static func randomSolution(using random: inout SplitMix64) -> [Int] {
        while true {
            let columns = random.shuffled(Array(0..<size))
            if (1..<size).allSatisfy({ abs(columns[$0] - columns[$0 - 1]) > 1 }) { return columns }
        }
    }

    /// Grows a region round each beacon, then moves cells between regions until the solution is
    /// the only one.
    /// - Returns: Nil if this start didn't lead to a well-shaped puzzle that can be reasoned out.
    private static func regions(for solution: [Int], using random: inout SplitMix64) -> [Int]? {
        guard var regions = grownRegions(round: solution, using: &random) else { return nil }
        for _ in 0..<40 {
            let solver = BeaconsSolver(regions: regions)
            guard let other = solver.solution(otherThan: solution) else {
                return isWellShaped(regions) && solver.reasoningSteps.map { $0 >= fewestSteps } == true ? regions : nil
            }
            // The other solution has one beacon in each region. Giving one of its cells to the
            // region next door leaves its old region without one, and rules it out.
            guard breakUp(other, keeping: solution, regions: &regions, using: &random) else { return nil }
        }
        return nil
    }

    /// Gives every cell to a region beside it. Each region grows at a pace of its own, because
    /// it's the small ones that make a puzzle: nine of a size leave too many solutions.
    private static func grownRegions(round solution: [Int], using random: inout SplitMix64) -> [Int]? {
        var regions = [Int](repeating: -1, count: cellCount)
        var sizes = [Int](repeating: 1, count: size)
        for (row, col) in solution.enumerated() { regions[row * size + col] = row }

        // One lot in the draw for the slowest region, nine for the fastest.
        let paces = random.shuffled(Array(1...size))
        var draw = paces.enumerated().flatMap { [Int](repeating: $0.offset, count: $0.element) }
        var edges = solution.enumerated().map { row, col in sides[row * size + col].filter { regions[$0] == -1 } }

        var unclaimed = cellCount - size
        while unclaimed > 0 {
            guard !draw.isEmpty else { return nil }
            let region = draw[random.next(below: draw.count)]
            edges[region].removeAll { regions[$0] != -1 }
            guard !edges[region].isEmpty, sizes[region] < largestRegion else {
                draw.removeAll { $0 == region }
                continue
            }
            let cell = edges[region][random.next(below: edges[region].count)]
            regions[cell] = region
            sizes[region] += 1
            edges[region] += sides[cell].filter { regions[$0] == -1 }
            unclaimed -= 1
        }
        return regions
    }

    private static func isWellShaped(_ regions: [Int]) -> Bool {
        var sizes = [Int](repeating: 0, count: size)
        for region in regions { sizes[region] += 1 }
        // One or two of the smallest are a way in. With more, puzzles all start the same.
        return sizes.allSatisfy { (smallestRegion...largestRegion).contains($0) }
            && sizes.count(where: { $0 == smallestRegion }) <= 2
    }

    private static func breakUp(
        _ other: [Int],
        keeping solution: [Int],
        regions: inout [Int],
        using random: inout SplitMix64
    ) -> Bool {
        for row in random.shuffled(Array(0..<size)) where other[row] != solution[row] {
            let cell = row * size + other[row]
            let region = regions[cell]
            guard regions.count(where: { $0 == region }) > smallestRegion else { continue }
            let near = random.shuffled(sides[cell])
            guard let next = near.first(where: { regions[$0] != region }) else { continue }
            regions[cell] = regions[next]
            if isConnected(region, from: region * size + solution[region], in: regions) { return true }
            regions[cell] = region
        }
        return false
    }

    /// Whether a region is still in one piece, starting from its beacon's cell.
    private static func isConnected(_ region: Int, from start: Int, in regions: [Int]) -> Bool {
        var reached = [start]
        var isReached = [Bool](repeating: false, count: cellCount)
        isReached[start] = true
        var next = 0
        while next < reached.count {
            for side in sides[reached[next]] where regions[side] == region && !isReached[side] {
                isReached[side] = true
                reached.append(side)
            }
            next += 1
        }
        return reached.count == regions.reduce(0) { $1 == region ? $0 + 1 : $0 }
    }
}

/// A small random number generator that will always give the same numbers for a seed, which the
/// system's don't promise.
struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    mutating func next(below limit: Int) -> Int { Int(next() % UInt64(limit)) }

    /// Shuffled here rather than by the standard library, whose method could change.
    mutating func shuffled<T>(_ items: [T]) -> [T] {
        var items = items
        for index in stride(from: items.count - 1, to: 0, by: -1) {
            items.swapAt(index, next(below: index + 1))
        }
        return items
    }
}
