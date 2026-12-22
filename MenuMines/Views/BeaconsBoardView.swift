import AppKit
import SwiftUI

/// The Beacons grid: colored regions, each outlined and set apart, and the player's marks.
///
/// Nothing here is said by color alone. Regions have outlines, a beacon that breaks a rule has a
/// warning badge, and VoiceOver gets each cell's region by number.
struct BeaconsBoardView: View {
    let board: BeaconsBoard
    let gameStatus: GameStatus
    let selectedRow: Int
    let selectedCol: Int
    let showsSelection: Bool
    let isMarkingMode: Bool
    /// False while something over the board has the player's attention.
    var isEnabled = true
    /// A click, or VoiceOver's activation.
    let onPlay: (Int, Int) -> Void
    let onMark: (Int, Int) -> Void
    /// A secondary press, which may be the start of a drag.
    let onSecondaryPress: (Int, Int) -> Void
    /// The mouse was dragged over a cell, the first one included.
    let onDrag: (Int, Int) -> Void
    let onDragEnd: () -> Void
    let onHover: (Int, Int, Bool) -> Void
    let onHoldChanged: (Bool) -> Void
    let onAccessibilityFocus: (Int, Int) -> Void

    @State private var hovered: BoardMouseView.Cell?
    @Environment(\.colorSchemeContrast) private var contrast

    /// How far a tile sits inside its cell. Half of Minesweeper's gap and a little: here the wider
    /// gaps are between regions.
    static let tileInset: CGFloat = 0.6

    private var isPlayable: Bool { !gameStatus.isFinished }

    var body: some View {
        let ruledOut = board.ruledOutByBeacons
        VStack(spacing: 0) {
            ForEach(0..<BeaconsBoard.size, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<BeaconsBoard.size, id: \.self) { col in
                        cell(row: row, col: col, isRuledOutByBeacon: ruledOut[row * BeaconsBoard.size + col])
                    }
                }
            }
        }
        .background { hoverTint }
        .background { RegionTiles(regions: board.puzzle.regions).accessibilityHidden(true) }
        .overlay { selectionRing }
        .overlay {
            BoardMouse(
                regions: board.puzzle.regions,
                isEnabled: isEnabled && isPlayable,
                onClick: { onPlay($0.row, $0.col) },
                onSecondaryPress: { onSecondaryPress($0.row, $0.col) },
                onDrag: { onDrag($0.row, $0.col) },
                onEnd: onDragEnd,
                onPressedChanged: onHoldChanged,
                onHover: hover
            )
            .accessibilityHidden(true)
        }
        .padding(GameBoardView.platePadding)
        .background(BoardPlate())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "board_accessibility_label"))
    }

    private func cell(row: Int, col: Int, isRuledOutByBeacon: Bool) -> some View {
        BeaconsCellView(
            region: board.puzzle.region(row: row, col: col),
            mark: board.mark(row: row, col: col),
            isRuledOutByBeacon: isRuledOutByBeacon,
            gameStatus: gameStatus,
            isMarkingMode: isMarkingMode,
            row: row,
            col: col,
            onPlay: { onPlay(row, col) },
            onMark: { onMark(row, col) },
            onAccessibilityFocus: { onAccessibilityFocus(row, col) }
        )
        .equatable()
    }

    private func hover(_ cell: BoardMouseView.Cell?) {
        guard cell != hovered else { return }
        if let hovered { onHover(hovered.row, hovered.col, false) }
        hovered = cell
        if let cell { onHover(cell.row, cell.col, true) }
    }

    /// Darkens the tile under the pointer, within its region's outline.
    private var hoverTint: some View {
        BoardPaletteReader { palette in
            if isPlayable, let hovered {
                let regions = board.puzzle.regions
                CellTiles(cornerRadius: palette.coveredCornerRadius) { $0 == hovered.row * BeaconsBoard.size + hovered.col }
                    .fill(palette.regionInk.opacity(0.14))
                    .clipShape(BeaconsRegionShape(
                        regions: regions,
                        region: board.puzzle.region(row: hovered.row, col: hovered.col),
                        inset: RegionTiles.inset(lineWidth: RegionTiles.lineWidth(isIncreasedContrast: contrast == .increased)),
                        cornerRadius: palette.regionCornerRadius
                    ))
                    .id(hovered)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.08), value: hovered)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var selectionRing: some View {
        if showsSelection {
            BoardPaletteReader { palette in
                MarkerRing(cornerRadius: palette.coveredCornerRadius)
                    .frame(width: CellMetrics.size, height: CellMetrics.size)
                    .position(
                        x: (CGFloat(selectedCol) + 0.5) * CellMetrics.size,
                        y: (CGFloat(selectedRow) + 0.5) * CellMetrics.size
                    )
            }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Cell

private struct BeaconsCellView: View, Equatable {
    let region: Int
    let mark: BeaconsBoard.Mark
    /// By another cell's. On a beacon that's a clash.
    let isRuledOutByBeacon: Bool
    let gameStatus: GameStatus
    let isMarkingMode: Bool
    let row: Int
    let col: Int
    let onPlay: () -> Void
    let onMark: () -> Void
    let onAccessibilityFocus: () -> Void

    @AccessibilityFocusState private var isAccessibilityFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    /// The closures are left out: they're rebuilt with every board and act on the cell alone.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.region == rhs.region && lhs.mark == rhs.mark
            && lhs.isRuledOutByBeacon == rhs.isRuledOutByBeacon && lhs.gameStatus == rhs.gameStatus
            && lhs.isMarkingMode == rhs.isMarkingMode && lhs.row == rhs.row && lhs.col == rhs.col
    }

    var body: some View {
        BoardPaletteReader { palette in
            // The tile itself is drawn with its region, underneath.
            ZStack { content(palette) }
        }
        .frame(width: CellMetrics.size, height: CellMetrics.size)
        // As on the other board, only what's named here moves, and never the whole grid.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: mark)
        // A solved board's beacons light one after another, from the top.
        .animation(
            reduceMotion ? nil : .easeOut(duration: 0.2).delay(Double(row) * 0.05),
            value: gameStatus == .won
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BeaconsBoard.accessibilityLabel(
            row: row, col: col, region: region, mark: mark, isRuledOutByBeacon: isRuledOutByBeacon
        ))
        .accessibilityHint(hint)
        .accessibilityAddTraits(.isButton)
        .accessibilityRespondsToUserInteraction(!gameStatus.isFinished)
        .accessibilityAction { onPlay() }
        .accessibilityAction(
            named: String(localized: mark == .ruledOut ? "beacons_action_clear" : "beacons_action_rule_out")
        ) { onMark() }
        .accessibilityFocused($isAccessibilityFocused)
        .onChange(of: isAccessibilityFocused) { _, focused in
            if focused { onAccessibilityFocus() }
        }
    }

    @ViewBuilder
    private func content(_ palette: BoardPalette) -> some View {
        switch mark {
        case .beacon:
            BeaconGlyph(size: 14, color: gameStatus == .won ? palette.regionLitInk : palette.regionInk)
                .scaleEffect(gameStatus == .won ? 1.12 : 1)
                .overlay(alignment: .bottomTrailing) {
                    if isRuledOutByBeacon {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color(nsColor: .systemRed))
                            .offset(x: 3, y: 3)
                    }
                }
                .transition(.scale(scale: 0.4).combined(with: .opacity))
        case .ruledOut:
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(palette.regionInk.opacity(BeaconMarkOpacity.ruledOut(isIncreasedContrast: contrast == .increased)))
        case .empty:
            if isRuledOutByBeacon, !gameStatus.isFinished {
                // The player's own mark, but fainter: it means the same.
                Image(systemName: "xmark")
                    .font(.system(size: 7, weight: .semibold))
                    .foregroundStyle(palette.regionInk.opacity(
                        BeaconMarkOpacity.ruledOutByBeacon(isIncreasedContrast: contrast == .increased)
                    ))
            }
        }
    }

    private var hint: String {
        guard !gameStatus.isFinished else { return "" }
        if isMarkingMode {
            return String(localized: mark == .ruledOut ? "beacons_hint_clear" : "beacons_hint_rule_out")
        }
        return String(localized: mark == .beacon ? "beacons_hint_remove" : "beacons_hint_place")
    }
}

/// How strongly the crosses are drawn. `BoardThemeTests` checks they can be seen on every region.
enum BeaconMarkOpacity {
    static func ruledOut(isIncreasedContrast: Bool) -> Double { isIncreasedContrast ? 1 : 0.75 }
    /// The automatic one is fainter than the player's own.
    static func ruledOutByBeacon(isIncreasedContrast: Bool) -> Double { isIncreasedContrast ? 0.75 : 0.5 }
}

// MARK: - Regions

/// The board under the marks: a rounded tile for every cell, as on the other board, and each
/// region's tiles held together by one rounded outline with the plate showing between them.
private struct RegionTiles: View {
    let regions: [Int]
    @Environment(\.colorSchemeContrast) private var contrast

    static func lineWidth(isIncreasedContrast: Bool) -> CGFloat { isIncreasedContrast ? 2 : 1.25 }
    /// Where the outline's middle runs. A heavier one grows inwards, so that the plate shows as
    /// much between regions.
    static func inset(lineWidth: CGFloat) -> CGFloat { 0.625 + lineWidth / 2 }

    var body: some View {
        let lineWidth = Self.lineWidth(isIncreasedContrast: contrast == .increased)
        BoardPaletteReader { palette in
            ForEach(0..<BeaconsBoard.size, id: \.self) { region in
                let shape = BeaconsRegionShape(
                    regions: regions, region: region,
                    inset: Self.inset(lineWidth: lineWidth), cornerRadius: palette.regionCornerRadius
                )
                shape
                    .fill(palette.region(region))
                    // Between the tiles, the same color with some of the ink in it.
                    .overlay(shape.fill(palette.regionInk.opacity(contrast == .increased ? 0.45 : 0.2)))
                    .overlay {
                        CellTiles(cornerRadius: palette.coveredCornerRadius) { regions[$0] == region }
                            .fill(palette.region(region))
                            .clipShape(shape)
                    }
                    .overlay {
                        shape.stroke(
                            palette.regionInk.opacity(contrast == .increased ? 1 : 0.6),
                            lineWidth: lineWidth
                        )
                    }
            }
        }
    }
}

/// The tiles of some of the cells, picked by index.
private struct CellTiles: Shape {
    let cornerRadius: CGFloat
    let includes: @Sendable (Int) -> Bool

    func path(in rect: CGRect) -> Path {
        let step = rect.width / CGFloat(BeaconsBoard.size)
        var path = Path()
        for index in 0..<BeaconsPuzzle.cellCount where includes(index) {
            let cell = CGRect(
                x: rect.minX + CGFloat(index % BeaconsBoard.size) * step,
                y: rect.minY + CGFloat(index / BeaconsBoard.size) * step,
                width: step, height: step
            )
            path.addRoundedRect(
                in: cell.insetBy(dx: BeaconsBoardView.tileInset, dy: BeaconsBoardView.tileInset),
                cornerSize: CGSize(width: cornerRadius, height: cornerRadius),
                style: .continuous
            )
        }
        return path
    }
}

// MARK: - Mouse

/// One view takes the whole grid's mouse, because a drag goes on being the business of the
/// view it began in, and here it has to cross cells.
private struct BoardMouse: NSViewRepresentable {
    /// Which puzzle it is. A press doesn't carry over to another.
    let regions: [Int]
    let isEnabled: Bool
    let onClick: (BoardMouseView.Cell) -> Void
    let onSecondaryPress: (BoardMouseView.Cell) -> Void
    let onDrag: (BoardMouseView.Cell) -> Void
    let onEnd: () -> Void
    let onPressedChanged: (Bool) -> Void
    let onHover: (BoardMouseView.Cell?) -> Void

    func makeNSView(context: Context) -> BoardMouseView {
        let view = BoardMouseView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: BoardMouseView, context: Context) {
        view.regions = regions
        view.isEnabled = isEnabled
        view.onClick = onClick
        view.onSecondaryPress = onSecondaryPress
        view.onDrag = onDrag
        view.onEnd = onEnd
        view.onPressedChanged = onPressedChanged
        view.onHover = onHover
    }
}

/// A click acts on release, on the cell it began on, as on the Minesweeper board, and dragging off
/// the board and letting go calls it off. Reaching another cell with the button down makes it a
/// drag, though not by a slip of a few points over the line. A secondary press acts at once and
/// can be dragged.
final class BoardMouseView: NSView {
    struct Cell: Hashable {
        let row: Int
        let col: Int
    }

    /// Whether the board is in play. A press or a pointer over it does nothing otherwise.
    var isEnabled = true {
        didSet {
            guard !isEnabled, oldValue else { return }
            cancelPress()
            afterUpdate { $0.onHover?(nil) }
        }
    }

    var regions: [Int] = [] {
        didSet {
            if regions != oldValue { cancelPress() }
        }
    }

    var onClick: ((Cell) -> Void)?
    var onSecondaryPress: ((Cell) -> Void)?
    var onDrag: ((Cell) -> Void)?
    var onEnd: (() -> Void)?
    var onPressedChanged: ((Bool) -> Void)?
    var onHover: ((Cell?) -> Void)?

    private enum Press {
        /// Down on a cell, and not yet anything more.
        case click(Cell, from: NSPoint)
        /// Going over cells, the latest one last. Nil once it's off the board.
        case drag(Cell?)
    }

    /// For what follows from a SwiftUI update, which mustn't change SwiftUI's state itself.
    private func afterUpdate(_ action: @escaping (BoardMouseView) -> Void) {
        DispatchQueue.main.async { [weak self] in
            if let self { action(self) }
        }
    }

    private var press: Press?
    /// The button the press belongs to. The other one does nothing until it's let go.
    private var pressedButton = Button.left

    private enum Button { case left, right }

    /// Whether a button may start a press. The same one twice means its release went missing.
    private func canPress(_ button: Button) -> Bool {
        isEnabled && (press == nil || pressedButton == button)
    }

    private var lastPoint = NSPoint.zero
    /// How far a click can slip and still be a click.
    private static let slop: CGFloat = 5

    override var isFlipped: Bool { true }

    /// The panel doesn't activate the app, so without this the first click would be lost.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func point(_ event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    func cell(at point: NSPoint) -> Cell? {
        guard bounds.contains(point) else { return nil }
        let row = Int(point.y / CellMetrics.size), col = Int(point.x / CellMetrics.size)
        return BeaconsBoard.contains(row: row, col: col) ? Cell(row: row, col: col) : nil
    }

    override func mouseDown(with event: NSEvent) {
        // Control-click is a secondary click.
        if event.modifierFlags.contains(.control) { return secondaryDown(event, .left) }
        guard canPress(.left), let cell = cell(at: point(event)) else { return }
        pressedButton = .left
        lastPoint = point(event)
        press = .click(cell, from: lastPoint)
        onPressedChanged?(true)
    }

    private func isWithinSlop(_ point: NSPoint, from start: NSPoint) -> Bool {
        hypot(point.x - start.x, point.y - start.y) <= Self.slop
    }

    override func mouseDragged(with event: NSEvent) { dragged(event, .left) }
    override func mouseUp(with event: NSEvent) { released(event, .left) }
    override func rightMouseDown(with event: NSEvent) { secondaryDown(event, .right) }
    override func rightMouseDragged(with event: NSEvent) { dragged(event, .right) }
    override func rightMouseUp(with event: NSEvent) { released(event, .right) }

    private func dragged(_ event: NSEvent, _ button: Button) {
        guard button == pressedButton else { return }
        let point = point(event)
        // Nothing says the pointer moved while a button is down but this.
        hover(at: point)
        if case .click(let start, let origin) = press {
            guard let cell = cell(at: point), cell != start, !isWithinSlop(point, from: origin) else { return }
            lastPoint = origin
            press = .drag(start)
            onDrag?(start)
        }
        guard case .drag(var last) = press else { return }
        // A fast drag skips over cells, so take in every one along the way.
        let steps = max(1, Int(hypot(point.x - lastPoint.x, point.y - lastPoint.y) / (CellMetrics.size / 3)))
        for step in 1...steps {
            let part = CGFloat(step) / CGFloat(steps)
            let along = cell(at: NSPoint(
                x: lastPoint.x + (point.x - lastPoint.x) * part,
                y: lastPoint.y + (point.y - lastPoint.y) * part
            ))
            // Moving about within a cell isn't going over it again.
            if let along, along != last { onDrag?(along) }
            last = along
        }
        press = .drag(last)
        lastPoint = point
    }

    private func released(_ event: NSEvent, _ button: Button) {
        guard button == pressedButton, let ended = press else { return }
        press = nil
        onPressedChanged?(false)
        hover(at: point(event))
        switch ended {
        case .click(let start, let origin):
            let point = point(event)
            if cell(at: point) == start || isWithinSlop(point, from: origin) { onClick?(start) }
        case .drag:
            onEnd?()
        }
    }

    /// Lets go of the button's press or drag, whatever the button does next.
    private func cancelPress() {
        guard press != nil else { return }
        press = nil
        afterUpdate {
            $0.onPressedChanged?(false)
            $0.onEnd?()
        }
    }

    private func secondaryDown(_ event: NSEvent, _ button: Button) {
        guard canPress(button), let cell = cell(at: point(event)) else { return }
        pressedButton = button
        lastPoint = point(event)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        press = .drag(cell)
        onSecondaryPress?(cell)
    }

    // MARK: Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseMoved(with event: NSEvent) {
        hover(at: point(event))
    }

    private func hover(at point: NSPoint) {
        guard isEnabled else { return }
        onHover?(cell(at: point))
    }

    override func mouseExited(with event: NSEvent) { onHover?(nil) }
}

#Preview {
    var board = BeaconsBoard(seed: 20_261_222)
    board.set(.beacon, row: 0, col: board.puzzle.solution[0])
    board.set(.ruledOut, row: 4, col: 4)
    return BeaconsBoardView(
        board: board, gameStatus: .playing, selectedRow: 2, selectedCol: 2, showsSelection: true,
        isMarkingMode: false, onPlay: { _, _ in }, onMark: { _, _ in },
        onSecondaryPress: { _, _ in }, onDrag: { _, _ in }, onDragEnd: {},
        onHover: { _, _, _ in }, onHoldChanged: { _ in }, onAccessibilityFocus: { _, _ in }
    )
    .padding()
}
