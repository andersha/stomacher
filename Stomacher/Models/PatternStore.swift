import Foundation
import SwiftUI
import OSLog

private let logger = Logger(subsystem: "no.abrahamsen.stomacher", category: "FileSystem")

enum CanvasTool: String, CaseIterable, Identifiable {
    case hand
    case paint
    case fill
    case erase
    case outline
    case select
    case pipette
    case replaceColor

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hand: "Flytt"
        case .paint: "Tegn"
        case .fill: "Fyll inn"
        case .erase: "Visk"
        case .outline: "Ytterkant"
        case .select: "Marker"
        case .pipette: "Pipette"
        case .replaceColor: "Bytt farge"
        }
    }

    var systemImage: String {
        switch self {
        case .hand: "hand.raised"
        case .paint: "paintbrush.pointed"
        case .fill: "square.fill"
        case .erase: "eraser"
        case .outline: "lasso"
        case .select: "selection.pin.in.out"
        case .pipette: "eyedropper"
        case .replaceColor: "arrow.triangle.2.circlepath"
        }
    }
}

struct PendingFillConfirmation: Identifiable {
    let id = UUID()
    var targets: [GridCoordinate]
    var swatchID: UUID

    var count: Int { targets.count }
}

enum SelectionMode: String, CaseIterable, Identifiable {
    case rectangle
    case singleCells

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rectangle: "Rektangel"
        case .singleCells: "Enkeltruter"
        }
    }
}

enum MoveMode: String, CaseIterable, Identifiable {
    case sheet
    case pattern

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sheet: "Ark"
        case .pattern: "Mønster"
        }
    }
}

@MainActor
final class PatternStore: ObservableObject {
    @Published var document: PatternDocument
    @Published var selectedSwatchID: UUID
    @Published var tool: CanvasTool = .paint
    @Published var moveMode: MoveMode = .sheet
    @Published var selectionMode: SelectionMode = .rectangle
    @Published var selection = Set<GridCoordinate>()
    @Published var clipboard: [GridCoordinate: UUID] = [:]
    @Published var zoom: CGFloat = 1
    @Published private(set) var patternMovePreviewOffset = GridCoordinate(x: 0, y: 0)
    @Published private(set) var selectionMovePreviewOffset = GridCoordinate(x: 0, y: 0)
    @Published private(set) var isMovingSelection = false
    @Published var usesApplePencilForEditing = false {
        didSet {
            UserDefaults.standard.set(usesApplePencilForEditing, forKey: Self.applePencilEditingKey)
        }
    }
    @Published var usesFingerToolWheel = false {
        didSet {
            UserDefaults.standard.set(usesFingerToolWheel, forKey: Self.fingerToolWheelKey)
        }
    }
    @Published var isAutolockEnabled = true {
        didSet {
            UserDefaults.standard.set(isAutolockEnabled, forKey: Self.autolockEnabledKey)
        }
    }
    @Published var lastTouchedCoordinate: GridCoordinate?
    @Published var statusMessage = "Klar"
    @Published var hasUnsavedChanges = false
    @Published var pendingFillConfirmation: PendingFillConfirmation?
    @Published private(set) var customPalettes: [PatternPalette] = []
    @Published private(set) var currentDocumentURL: URL?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    // ponytail: hvert steg er en full kopi av dokumentet; 30 steg holder minnet nede.
    // Bytt til diff-baserte steg hvis det trengs mye lengre historikk.
    private let maximumHistoryDepth = 30
    private static let applePencilEditingKey = "no.abrahamsen.stomacher.usesApplePencilForEditing"
    private static let fingerToolWheelKey = "no.abrahamsen.stomacher.usesFingerToolWheel"
    private static let autolockEnabledKey = "no.abrahamsen.stomacher.isAutolockEnabled"
    private let customPalettesKey = "no.abrahamsen.stomacher.customPalettes"
    private var autosaveTask: Task<Void, Never>?
    /// Brukes av testene for å lagre i en midlertidig mappe i stedet for iCloud/Documents.
    var saveDirectoryOverride: URL?
    /// Her huskes filer utenfor appens mapper. Testene bruker en egen suite.
    var externalFileDefaults = UserDefaults.standard
    private static let externalFileBookmarksKey = "no.abrahamsen.stomacher.externalFileBookmarks"
    // ponytail: inntil 30 filer utenfor appens mapper huskes; den eldste faller ut.
    private static let maximumExternalFiles = 30
    private var selectionAnchor: GridCoordinate?
    private var interactionPreviousCoordinate: GridCoordinate?
    private var patternMoveSnapshot: PatternMoveSnapshot?
    private var patternMoveAppliedOffset = GridCoordinate(x: 0, y: 0)
    private var selectionMoveSnapshot: SelectionMoveSnapshot?
    private var undoStack: [PatternHistorySnapshot] = []
    private var redoStack: [PatternHistorySnapshot] = []
    private var activeHistorySnapshot: PatternHistorySnapshot?
    private var activeHistoryDidChange = false

    private struct PatternAreaCacheKey: Equatable {
        var outlineCells: Set<GridCoordinate>
        var width: Int
        var height: Int
    }

    private var patternAreaCache: (key: PatternAreaCacheKey, value: PatternDocument.PatternArea?)?

    init(document: PatternDocument = PatternDocument()) {
        self.document = document
        self.selectedSwatchID = document.palette.first?.id ?? UUID()
        self.usesApplePencilForEditing = UserDefaults.standard.bool(forKey: Self.applePencilEditingKey)
        self.usesFingerToolWheel = UserDefaults.standard.bool(forKey: Self.fingerToolWheelKey)
        self.isAutolockEnabled = UserDefaults.standard.object(forKey: Self.autolockEnabledKey) as? Bool ?? true
        self.customPalettes = Self.loadCustomPalettes(key: customPalettesKey)
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        normalizeCurrentPalette()
    }

    var selectedSwatch: PaletteSwatch? {
        document.palette.first { $0.id == selectedSwatchID }
    }

    var palettes: [PatternPalette] {
        let storedPalettes = PatternPalette.builtInPalettes + customPalettes
        guard !storedPalettes.contains(where: { $0.id == document.paletteID }) else {
            return storedPalettes
        }

        return storedPalettes + [selectedPalette]
    }

    var selectedPalette: PatternPalette {
        PatternPalette(
            id: document.paletteID,
            name: document.paletteName,
            swatches: document.palette
        )
    }

    var canDeleteSelectedPalette: Bool {
        customPalettes.contains { $0.id == document.paletteID }
    }

    var documentURL: URL {
        stomacherDocumentsDirectory.appendingPathComponent("bringeduk-\(document.id.uuidString).stom")
    }

    var sewingCurrentCoordinate: GridCoordinate? {
        guard document.isProtected else { return nil }
        return document.sewingProgress?.current
    }

    var sewingPassedCells: Set<GridCoordinate> {
        guard document.isProtected, let progress = document.sewingProgress else { return [] }
        let traversal = sewingTraversal(from: progress.startCorner)
        guard let currentIndex = traversal.firstIndex(of: progress.current), currentIndex > 0 else { return [] }
        return Set(traversal[..<currentIndex])
    }

    /// Mellomlagret variant av `document.computePatternArea()`. Selve
    /// utregningen er et helt rutenett-gjennomløp (flood fill + inversjon),
    /// så vi unngår å gjøre den på nytt for hver SwiftUI-tegning (f.eks. under
    /// pinch-to-zoom eller panorering) med mindre ytterkanten eller
    /// arkstørrelsen faktisk har endret seg.
    var activePatternArea: PatternDocument.PatternArea? {
        let key = PatternAreaCacheKey(outlineCells: document.outlineCells, width: document.width, height: document.height)
        if let patternAreaCache, patternAreaCache.key == key {
            return patternAreaCache.value
        }
        let value = document.computePatternArea()
        patternAreaCache = (key, value)
        return value
    }

    /// Bruker den mellomlagrede mønsterflaten i stedet for
    /// `document.isWithinPatternArea`, som regner ut hele flaten på nytt for
    /// hvert kall. Det gjorde rektangelmarkering, tegning, lim inn og
    /// generering svært tregt når mønsteret har egen ytterkant.
    private func isWithinPatternArea(_ coordinate: GridCoordinate) -> Bool {
        activePatternArea?.insideCells.contains(coordinate) ?? true
    }

    private func sewingTraversal(from startCorner: SewingStartCorner) -> [GridCoordinate] {
        document.sewingTraversal(from: startCorner, patternArea: activePatternArea?.insideCells)
    }

    var canAdvanceSewingCell: Bool {
        nextSewingCell() != nil
    }

    var canAdvanceSewingLine: Bool {
        nextSewingLineStart() != nil
    }

    func updateTitle(_ title: String) {
        guard canEditPattern else { return }
        guard document.title != title else { return }
        beginUndoStep()
        document.title = title
        touch()
        commitUndoStep()
    }

    func updateDescription(_ description: String) {
        guard canEditPattern else { return }
        guard document.patternDescription != description else { return }
        beginUndoStep()
        document.patternDescription = description
        touch()
        commitUndoStep()
        statusMessage = "Oppdatert beskrivelse"
    }

    func updateTechnique(_ technique: PatternTechnique) {
        guard canEditPattern else { return }
        guard document.technique != technique else { return }
        beginUndoStep()
        document.technique = technique
        touch()
        commitUndoStep()
    }

    func updateGridBlockSize(_ gridBlockSize: Int) {
        guard canEditPattern else { return }
        let normalizedGridBlockSize = PatternDocument.normalizedGridBlockSize(gridBlockSize)
        guard document.gridBlockSize != normalizedGridBlockSize else { return }
        beginUndoStep()
        document.gridBlockSize = normalizedGridBlockSize
        touch()
        commitUndoStep()
    }

    func updateHideUnusedArea(_ hideUnusedArea: Bool) {
        guard canEditPattern else { return }
        guard document.hideUnusedArea != hideUnusedArea else { return }
        beginUndoStep()
        document.hideUnusedArea = hideUnusedArea
        touch()
        commitUndoStep()
    }

    func updateProtected(_ isProtected: Bool) {
        guard document.isProtected != isProtected else { return }
        beginUndoStep()
        document.isProtected = isProtected
        if isProtected {
            tool = .hand
            moveMode = .sheet
            selection.removeAll()
            statusMessage = "Mønsteret er beskyttet"
        } else {
            statusMessage = "Beskyttelse er slått av"
        }
        touch()
        commitUndoStep()
    }

    func startSewing(from startCorner: SewingStartCorner) {
        guard document.isProtected else { return }
        guard let current = sewingTraversal(from: startCorner).first else {
            statusMessage = "Ingen ruter å sy"
            return
        }

        document.sewingProgress = SewingProgress(startCorner: startCorner, current: current)
        tool = .hand
        moveMode = .sheet
        selection.removeAll()
        zoom = 2.4
        touch()
        statusMessage = "Sy: \(current.x), \(current.y)"
    }

    func resumeSewing() {
        guard document.isProtected, document.sewingProgress != nil else { return }
        tool = .hand
        moveMode = .sheet
        zoom = 2.4
        statusMessage = "Sy videre"
    }

    func advanceSewingCell() {
        guard let next = nextSewingCell() else {
            statusMessage = "Siste rute"
            return
        }

        document.sewingProgress?.current = next
        touch()
        statusMessage = "Sy: \(next.x), \(next.y)"
    }

    func advanceSewingLine() {
        guard let next = nextSewingLineStart() else {
            statusMessage = "Siste linje"
            return
        }

        document.sewingProgress?.current = next
        touch()
        statusMessage = "Sy: \(next.x), \(next.y)"
    }

    func jumpSewing(to coordinate: GridCoordinate) {
        guard document.isProtected, let progress = document.sewingProgress else { return }
        guard document.cells[coordinate] != nil else { return }
        let traversal = sewingTraversal(from: progress.startCorner)
        guard traversal.contains(coordinate) else { return }

        document.sewingProgress?.current = coordinate
        touch()
        statusMessage = "Sy: \(coordinate.x), \(coordinate.y)"
    }

    func cancelSewing() {
        guard document.sewingProgress != nil else { return }
        document.sewingProgress = nil
        touch()
        statusMessage = "Sy-fremdrift avbrutt"
    }

    func togglePaintAndEraseFromPencilDoubleTap() {
        guard canEditPattern else { return }
        if tool == .erase {
            tool = .paint
            statusMessage = "Tegn"
        } else {
            tool = .erase
            statusMessage = "Visk"
        }
    }

    func beginInteraction(at coordinate: GridCoordinate) {
        if document.isProtected {
            jumpSewing(to: coordinate)
            return
        }

        guard canEditPattern else { return }
        guard contains(coordinate) else { return }

        if tool == .fill {
            requestFill(at: coordinate)
            return
        }

        if tool == .select, selection.contains(coordinate) {
            beginSelectionMove(at: coordinate)
            return
        }

        selectionAnchor = coordinate
        interactionPreviousCoordinate = coordinate

        if tool == .hand, moveMode == .pattern {
            beginPatternMove(at: coordinate)
        } else if tool == .select, selectionMode == .rectangle {
            selectRectangle(from: coordinate, to: coordinate)
        } else {
            handleTapOrDrag(at: coordinate)
        }
    }

    func updateInteraction(at coordinate: GridCoordinate) {
        if document.isProtected {
            jumpSewing(to: coordinate)
            return
        }

        guard canEditPattern else { return }
        if isMovingSelection {
            updateSelectionMove(to: coordinate)
            return
        }
        if tool == .hand, moveMode == .pattern {
            updatePatternMove(to: coordinate)
            return
        }

        guard contains(coordinate) else { return }
        guard tool != .fill else { return }

        if tool == .outline, let previous = interactionPreviousCoordinate {
            addOutlineLine(from: previous, to: coordinate)
            interactionPreviousCoordinate = coordinate
        } else if tool == .select, selectionMode == .rectangle, let selectionAnchor {
            selectRectangle(from: selectionAnchor, to: coordinate)
        } else {
            handleTapOrDrag(at: coordinate)
        }
    }

    func endInteraction() {
        commitPatternMove()
        commitSelectionMove()
        commitUndoStep()
        selectionAnchor = nil
        interactionPreviousCoordinate = nil
        patternMoveSnapshot = nil
        patternMovePreviewOffset = GridCoordinate(x: 0, y: 0)
        patternMoveAppliedOffset = GridCoordinate(x: 0, y: 0)
        selectionMoveSnapshot = nil
        isMovingSelection = false
        selectionMovePreviewOffset = GridCoordinate(x: 0, y: 0)
    }

    func handleTapOrDrag(at coordinate: GridCoordinate) {
        guard canEditPattern else {
            statusMessage = "Mønsteret er beskyttet"
            return
        }
        guard contains(coordinate) else { return }
        lastTouchedCoordinate = coordinate

        switch tool {
        case .hand:
            statusMessage = "Flytt mønsteret"
        case .paint:
            guard isWithinPatternArea(coordinate) else {
                statusMessage = "Utenfor ytterkant"
                return
            }
            guard document.cells[coordinate] != selectedSwatchID else { return }
            beginUndoStep()
            document.cells[coordinate] = selectedSwatchID
            selection.removeAll()
            touch()
        case .fill:
            statusMessage = "Trykk i et område for å fylle"
        case .erase:
            let hasCell = document.cells[coordinate] != nil
            let hasOutline = document.outlineCells.contains(coordinate)
            guard hasCell || hasOutline else {
                selection.remove(coordinate)
                statusMessage = "Visket"
                return
            }
            beginUndoStep()
            let removedOutline = document.outlineCells.remove(coordinate) != nil
            document.cells.removeValue(forKey: coordinate)
            selection.remove(coordinate)
            touch()
            statusMessage = removedOutline ? "Fjernet ytterkant" : "Visket"
        case .outline:
            guard !document.outlineCells.contains(coordinate) else { return }
            beginUndoStep()
            document.outlineCells.insert(coordinate)
            selection.removeAll()
            touch()
            statusMessage = activePatternArea == nil ? "Tegn en lukket ytterkant" : "Ytterkant"
        case .select:
            guard isWithinPatternArea(coordinate) else {
                statusMessage = "Utenfor ytterkant"
                return
            }
            selection.insert(coordinate)
            statusMessage = "\(selection.count) markert"
        case .pipette:
            if let swatchID = document.cells[coordinate] {
                selectedSwatchID = swatchID
                tool = .paint
            }
        case .replaceColor:
            statusMessage = "Velg farger i verktøypanelet"
        }
    }

    func clearSelection() {
        selection.removeAll()
    }

    func copySelection() {
        clipboard = clipboardSnapshotForSelection()
        statusMessage = "Kopierte \(clipboard.count) felt"
    }

    func cutSelection() {
        guard canEditPattern else { return }
        let snapshot = clipboardSnapshotForSelection()
        guard !snapshot.isEmpty else { return }

        beginUndoStep()
        clipboard = snapshot
        clearCells(in: selection)
        touch()
        commitUndoStep()
        statusMessage = "Klippet ut \(clipboard.count) felt"
    }

    func pasteClipboard() {
        guard canEditPattern else { return }
        guard !clipboard.isEmpty else { return }
        let origin = lastTouchedCoordinate ?? GridCoordinate(x: document.width / 2, y: document.height / 2)

        var didChange = false
        for (offset, swatchID) in clipboard {
            let target = GridCoordinate(x: origin.x + offset.x, y: origin.y + offset.y)
            guard contains(target) else { continue }
            guard isWithinPatternArea(target) else { continue }
            if !didChange, document.cells[target] != swatchID {
                beginUndoStep()
                didChange = true
            }
            document.cells[target] = swatchID
        }

        selection = Set(clipboard.keys.map { GridCoordinate(x: origin.x + $0.x, y: origin.y + $0.y) })
        if didChange {
            touch()
            commitUndoStep()
        }
        statusMessage = "Limte inn \(clipboard.count) felt"
    }

    func mirrorSelectionHorizontally() {
        guard canEditPattern else { return }
        transformSelection { coordinate, bounds in
            GridCoordinate(x: bounds.maxX - (coordinate.x - bounds.minX), y: coordinate.y)
        }
    }

    func mirrorSelectionVertically() {
        guard canEditPattern else { return }
        transformSelection { coordinate, bounds in
            GridCoordinate(x: coordinate.x, y: bounds.maxY - (coordinate.y - bounds.minY))
        }
    }

    func rotateSelectionClockwise() {
        guard canEditPattern else { return }
        guard let bounds = selection.bounds else { return }
        let snapshot = selectedPaintedCells()
        guard !snapshot.isEmpty else { return }
        beginUndoStep()
        clearCells(in: selection)

        var newSelection = Set<GridCoordinate>()
        for (coordinate, swatchID) in snapshot {
            let dx = coordinate.x - bounds.minX
            let dy = coordinate.y - bounds.minY
            let target = GridCoordinate(x: bounds.minX + bounds.height - 1 - dy, y: bounds.minY + dx)
            guard contains(target), isWithinPatternArea(target) else { continue }
            document.cells[target] = swatchID
            newSelection.insert(target)
        }

        selection = newSelection
        touch()
        commitUndoStep()
    }

    func completeQuarterAsSquare() {
        guard canEditPattern else { return }
        guard let bounds = selection.bounds else { return }
        let snapshot = selectedPaintedCells()
        guard !snapshot.isEmpty else { return }
        beginUndoStep()
        var newSelection = selection

        for (coordinate, swatchID) in snapshot {
            let dx = coordinate.x - bounds.minX
            let dy = coordinate.y - bounds.minY
            let targets = [
                GridCoordinate(x: bounds.minX + dx, y: bounds.minY + dy),
                GridCoordinate(x: bounds.minX + (bounds.width * 2 - 1 - dx), y: bounds.minY + dy),
                GridCoordinate(x: bounds.minX + dx, y: bounds.minY + (bounds.height * 2 - 1 - dy)),
                GridCoordinate(x: bounds.minX + (bounds.width * 2 - 1 - dx), y: bounds.minY + (bounds.height * 2 - 1 - dy))
            ]

            for target in targets where contains(target) && isWithinPatternArea(target) {
                document.cells[target] = swatchID
                newSelection.insert(target)
            }
        }

        selection = newSelection
        touch()
        commitUndoStep()
        statusMessage = "Bygget kvadrat fra markert kvart"
    }

    func replaceColor(from source: UUID, to target: UUID) {
        guard canEditPattern else { return }
        guard source != target else { return }
        guard document.cells.values.contains(source) else { return }
        beginUndoStep()
        for (coordinate, swatchID) in document.cells where swatchID == source {
            document.cells[coordinate] = target
        }
        touch()
        commitUndoStep()
        statusMessage = "Byttet farge"
    }

    // MARK: - Mønstergenerering

    /// Motivet som er bygd fra gjeldende markering, normalisert til (0,0).
    /// Brukes som inngang til all prosedyrebasert generering.
    var currentMotif: PatternMotif? {
        let snapshot = clipboardSnapshotForSelection()
        guard !snapshot.isEmpty else { return nil }
        return PatternMotif(cells: snapshot)
    }

    func generateSymmetry(_ kind: SymmetryKind) {
        guard canEditPattern else { return }
        guard let motif = currentMotif, let bounds = selection.bounds else {
            statusMessage = "Marker et motiv først"
            return
        }
        let generated = PatternGenerator.symmetry(kind, motif: motif)
        if applyMotif(generated, anchoredAt: GridCoordinate(x: bounds.minX, y: bounds.minY)) {
            statusMessage = "Genererte: \(kind.title)"
        }
    }

    func generateTiling(_ options: TilingOptions) {
        guard canEditPattern else { return }
        guard let motif = currentMotif, let bounds = selection.bounds else {
            statusMessage = "Marker et motiv først"
            return
        }
        let generated = PatternGenerator.tiled(options, motif: motif)
        if applyMotif(generated, anchoredAt: GridCoordinate(x: bounds.minX, y: bounds.minY)) {
            let count = max(1, options.columns) * max(1, options.rows)
            statusMessage = "Flisla \(count) motiv"
        }
    }

    /// Plasserer et generert motiv på rutenettet med anker i øvre venstre hjørne.
    /// Følger samme angre-mønster som `pasteClipboard()` og klamper til både
    /// rutenettkant og aktiv ytterkant. Returnerer `false` hvis ingen ruter fikk
    /// plass (da legges det ingen oppføring i angre-stakken).
    @discardableResult
    private func applyMotif(_ motif: PatternMotif, anchoredAt anchor: GridCoordinate) -> Bool {
        guard canEditPattern, !motif.isEmpty else { return false }

        beginUndoStep()
        var placed = Set<GridCoordinate>()
        placed.reserveCapacity(motif.cells.count)
        for (offset, swatchID) in motif.cells {
            let target = GridCoordinate(x: anchor.x + offset.x, y: anchor.y + offset.y)
            guard contains(target), isWithinPatternArea(target) else { continue }
            document.cells[target] = swatchID
            placed.insert(target)
        }

        guard !placed.isEmpty else {
            commitUndoStep()
            statusMessage = "Ingen ruter fikk plass"
            return false
        }

        selection = placed
        touch()
        commitUndoStep()
        return true
    }

    func confirmPendingFill() {
        guard canEditPattern else { return }
        guard let pendingFillConfirmation else { return }
        self.pendingFillConfirmation = nil
        applyFill(targets: pendingFillConfirmation.targets, swatchID: pendingFillConfirmation.swatchID)
    }

    func cancelPendingFill() {
        pendingFillConfirmation = nil
    }

    func applyPalette(id: UUID) {
        guard canEditPattern else { return }
        guard let palette = palettes.first(where: { $0.id == id }) else { return }
        guard document.paletteID != palette.id || document.paletteName != palette.name || document.palette != PatternPalette.normalizedSwatches(palette.swatches) else { return }
        beginUndoStep()
        document.paletteID = palette.id
        document.paletteName = palette.name
        document.palette = PatternPalette.normalizedSwatches(palette.swatches)
        selectedSwatchID = document.palette.first(where: { $0.id == selectedSwatchID })?.id ?? document.palette.first?.id ?? selectedSwatchID
        touch()
        commitUndoStep()
        statusMessage = "Palett: \(palette.name)"
    }

    func saveCustomPalette(name: String, swatches: [PaletteSwatch], replacing paletteID: UUID?) {
        guard canEditPattern else { return }
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let paletteName = cleanedName.isEmpty ? "Egendefinert palett" : cleanedName
        let normalizedSwatches = PatternPalette.normalizedSwatches(swatches)

        let palette: PatternPalette
        if let paletteID, let index = customPalettes.firstIndex(where: { $0.id == paletteID }) {
            palette = PatternPalette(id: paletteID, name: paletteName, swatches: normalizedSwatches)
            customPalettes[index] = palette
        } else {
            palette = PatternPalette(id: UUID(), name: paletteName, swatches: normalizedSwatches)
            customPalettes.append(palette)
        }

        persistCustomPalettes()
        applyPalette(id: palette.id)
        statusMessage = "Lagret palett: \(palette.name)"
    }

    func deleteCustomPalette(id: UUID) {
        guard canEditPattern else { return }
        guard let index = customPalettes.firstIndex(where: { $0.id == id }) else { return }
        let deletedName = customPalettes[index].name
        customPalettes.remove(at: index)
        persistCustomPalettes()

        if document.paletteID == id {
            applyPalette(id: PatternPalette.standardID)
        }

        statusMessage = "Slettet palett: \(deletedName)"
    }

    func croppedPaintedCellCount(width: Int, height: Int) -> Int {
        document.cells.keys.filter { coordinate in
            coordinate.x < 0 || coordinate.x >= width || coordinate.y < 0 || coordinate.y >= height
        }.count
    }

    func resize(width: Int, height: Int) {
        guard canEditPattern else { return }
        guard document.width != width || document.height != height else { return }
        beginUndoStep()
        document.width = width
        document.height = height
        document.cells = document.cells.filter { coordinate, _ in
            coordinate.x >= 0 && coordinate.x < width && coordinate.y >= 0 && coordinate.y < height
        }
        document.outlineCells = document.outlineCells.filter { coordinate in
            coordinate.x >= 0 && coordinate.x < width && coordinate.y >= 0 && coordinate.y < height
        }
        selection = selection.filter { coordinate in
            coordinate.x >= 0 && coordinate.x < width && coordinate.y >= 0 && coordinate.y < height
        }
        touch()
        commitUndoStep()
        statusMessage = "Endret arbeidsflate"
    }

    var containerDocumentsURL: URL? {
        try? defaultExportDirectory().url
    }

    func save() throws {
        if let currentDocumentURL, fileMayBeOverwritten(at: currentDocumentURL) {
            try save(to: currentDocumentURL)
        } else {
            try saveToDefaultLocation()
        }
    }

    func save(to url: URL) throws {
        logger.info("Saving to: \(url.path, privacy: .public)")
        try writeDocument(to: url)
        markSaved(to: url)
    }

    func saveToDefaultLocation(filename: String? = nil) throws {
        let directory = try defaultExportDirectory().url
        let requestedFilename = filename ?? document.title.stomFileName
        let url = uniqueFileURL(in: directory, filename: requestedFilename)
        try save(to: url)
    }

    func prepareExportCopy(filename: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("StomacherExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let url = directory.appendingPathComponent(filename)
        try writeDocument(to: url)
        return url
    }

    /// Lagrer rett til dokumentets fil når det har et lagringssted. Et mønster
    /// som ikke er lagret før, får sin egen nye fil (unikt navn etter tittelen)
    /// og lagres videre der. Autosave skriver aldri over en fil som tilhører et
    /// annet mønster: er filen et annet mønster (annen id) eller ulesbar, lages
    /// en ny fil i stedet.
    func autosaveIfNeeded() throws {
        guard hasUnsavedChanges else { return }

        if let currentDocumentURL, fileMayBeOverwritten(at: currentDocumentURL) {
            logger.info("Autosaving to document: \(currentDocumentURL.path, privacy: .public)")
            try writeDocument(to: currentDocumentURL)
            markSaved(message: "Autosave lagret")
            return
        }

        let directory = try defaultExportDirectory().url
        let url = uniqueFileURL(in: directory, filename: document.title.stomFileName)
        logger.info("Autosaving new pattern to its own file: \(url.path, privacy: .public)")
        try writeDocument(to: url)
        markSaved(to: url, message: "Autosave lagret som «\(url.deletingPathExtension().lastPathComponent)»")
    }

    /// Sann bare når filen ikke finnes ennå, eller inneholder dette mønsteret (samme id).
    /// Slik kan lagring aldri skrive over et annet mønster, f.eks. den gamle
    /// felles `autosave.stom` fra tidligere versjoner.
    func fileMayBeOverwritten(at url: URL) -> Bool {
        let isAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if isAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        guard let data = try? Data(contentsOf: url),
              let existing = try? decoder.decode(StoredDocumentID.self, from: data) else {
            logger.warning("Will not overwrite unreadable file: \(url.path, privacy: .public)")
            return false
        }
        if existing.id != document.id {
            logger.warning("Will not overwrite another pattern: \(url.path, privacy: .public)")
            return false
        }
        return true
    }

    /// Alle lagrede mønstre, nyeste først: iCloud-mappen og de lokale mappene
    /// (brukt av eldre versjoner og når iCloud er av), også filer som bare
    /// ligger i iCloud og ikke er lastet ned på enheten ennå.
    func savedPatternFiles() -> [SavedPatternFile] {
        let directories = savedPatternDirectories
        var seen = Set<String>()
        var files: [SavedPatternFile] = []
        for directory in directories where seen.insert(directory.standardizedFileURL.path).inserted {
            let urls = (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey]
            )) ?? []

            for url in urls {
                let name = url.lastPathComponent
                let modifiedAt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast

                if url.pathExtension == "stom", !name.hasPrefix(".") {
                    files.append(SavedPatternFile(url: url, modifiedAt: modifiedAt, isDownloaded: true))
                } else if name.hasPrefix("."), name.hasSuffix(".stom.icloud") {
                    // iCloud-plassholder (.Navn.stom.icloud): filen finnes, men er ikke lastet ned.
                    let realName = String(name.dropFirst().dropLast(".icloud".count))
                    let realURL = directory.appendingPathComponent(realName)
                    try? FileManager.default.startDownloadingUbiquitousItem(at: realURL)
                    files.append(SavedPatternFile(url: realURL, modifiedAt: modifiedAt, isDownloaded: false))
                }
            }
        }

        var listedPaths = Set(files.map { $0.url.resolvingSymlinksInPath().path })
        for url in externalFileURLs() where listedPaths.insert(url.resolvingSymlinksInPath().path).inserted {
            let isAccessing = url.startAccessingSecurityScopedResource()
            defer {
                if isAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            // ponytail: filer som ikke finnes nå (flyttet, slettet eller utilgjengelig) hoppes over, men glemmes ikke.
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let modifiedAt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            files.append(SavedPatternFile(
                url: url,
                modifiedAt: modifiedAt,
                isDownloaded: true,
                location: url.deletingLastPathComponent().lastPathComponent
            ))
        }

        return files.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    /// Mappene Åpne leser: iCloud-mappen og de lokale mappene (brukt av eldre
    /// versjoner og når iCloud er av).
    private var savedPatternDirectories: [URL] {
        if let saveDirectoryOverride {
            return [saveDirectoryOverride]
        }

        var directories: [URL] = []
        if let cloud = try? defaultExportDirectory().url {
            directories.append(cloud)
        }
        directories.append(documentsDirectory.appendingPathComponent("Stomacher", isDirectory: true))
        directories.append(documentsDirectory)
        return directories
    }

    /// Husker en fil som ligger utenfor appens mapper (f.eks. et sted i Filer),
    /// så den vises under Åpne selv om Lagre skriver den tilbake dit den lå.
    func rememberExternalFile(_ url: URL) {
        let folder = url.deletingLastPathComponent().resolvingSymlinksInPath().path
        let appFolders = savedPatternDirectories.map { $0.resolvingSymlinksInPath().path }
        guard !appFolders.contains(folder),
              !url.resolvingSymlinksInPath().path.hasPrefix(Bundle.main.bundleURL.resolvingSymlinksInPath().path),
              !url.resolvingSymlinksInPath().path.hasPrefix(FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path) else {
            return
        }

        let isAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if isAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let bookmark = try? url.bookmarkData() else {
            logger.warning("Could not bookmark external file: \(url.path, privacy: .public)")
            return
        }

        let path = url.resolvingSymlinksInPath().path
        var bookmarks = storedExternalBookmarks().filter { resolveBookmark($0)?.resolvingSymlinksInPath().path != path }
        bookmarks.insert(bookmark, at: 0)
        externalFileDefaults.set(Array(bookmarks.prefix(Self.maximumExternalFiles)), forKey: Self.externalFileBookmarksKey)
    }

    /// Fjerner filen fra Åpne-listen. Selve filen røres ikke.
    func forgetExternalFile(_ url: URL) {
        let path = url.resolvingSymlinksInPath().path
        let bookmarks = storedExternalBookmarks().filter { resolveBookmark($0)?.resolvingSymlinksInPath().path != path }
        externalFileDefaults.set(bookmarks, forKey: Self.externalFileBookmarksKey)
    }

    private func externalFileURLs() -> [URL] {
        storedExternalBookmarks().compactMap(resolveBookmark)
    }

    private func storedExternalBookmarks() -> [Data] {
        externalFileDefaults.array(forKey: Self.externalFileBookmarksKey) as? [Data] ?? []
    }

    private func resolveBookmark(_ bookmark: Data) -> URL? {
        var isStale = false
        return try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
    }

    func startAutosave() {
        guard autosaveTask == nil else { return }

        autosaveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 120 * 1_000_000_000)
                guard !Task.isCancelled else { return }
                self?.runAutosave()
            }
        }
    }

    func stopAutosave() {
        autosaveTask?.cancel()
        autosaveTask = nil
    }

    func runAutosave() {
        do {
            try autosaveIfNeeded()
        } catch {
            statusMessage = "Autosave feilet: \(error.localizedDescription)"
        }
    }

    func load(url: URL) throws {
        logger.info("Loading from: \(url.path, privacy: .public)")
        let data = try Data(contentsOf: url)
        document = try decoder.decode(PatternDocument.self, from: data)
        normalizeCurrentPalette()
        selectedSwatchID = document.palette.first?.id ?? selectedSwatchID
        selection.removeAll()
        clipboard.removeAll()
        currentDocumentURL = url
        rememberExternalFile(url)
        statusMessage = "Åpnet \(document.title)"
        hasUnsavedChanges = false
        resetHistory()
    }

    /// Innebygde eksempelmønstre i app-pakken (Stomacher/Examples, lages av lag_eksempler.py).
    static let exampleNames = ["Første bringeduk", "Stjerneruter med skrå bunn", "Belte til Stjerneruter", "Stjerne i korssting med skrå bunn", "Åttebladrose", "Kryss og roser", "Belteborde", "Kors og rombe"]

    static var exampleURLs: [URL] {
        exampleNames.compactMap { Bundle.main.url(forResource: $0, withExtension: "stom") }
    }

    /// Åpner et eksempel som et nytt, ulagret mønster, så originalen i app-pakken aldri skrives over.
    func loadExample(url: URL) throws {
        try load(url: url)
        document.id = UUID()
        document.createdAt = Date()
        document.updatedAt = Date()
        currentDocumentURL = nil
        statusMessage = "Åpnet eksempelet \(document.title). Lagre for å beholde endringer."
    }

    func newDocument() {
        document = PatternDocument()
        normalizeCurrentPalette()
        selectedSwatchID = document.palette.first?.id ?? selectedSwatchID
        selection.removeAll()
        clipboard.removeAll()
        resetForNewDocument(message: "Ny arbeidsflate")
    }

    /// Nytt belte som matcher gjeldende mønster: samme palett og teknikk, langt
    /// og smalt rutenett. Utklippstavlen beholdes, så et kopiert motiv fra
    /// bringeduken kan limes rett inn (fargene peker på samme palett).
    func newMatchingBelt() {
        let source = document
        document = PatternDocument(
            title: source.title.isEmpty || source.title == "Ny bringeduk" ? "Nytt belte" : "\(source.title) – belte",
            technique: source.technique,
            width: 400,
            height: 20,
            gridBlockSize: source.gridBlockSize,
            paletteID: source.paletteID,
            paletteName: source.paletteName,
            palette: source.palette
        )
        normalizeCurrentPalette()
        if !document.palette.contains(where: { $0.id == selectedSwatchID }) {
            selectedSwatchID = document.palette.first?.id ?? selectedSwatchID
        }
        selection.removeAll()
        resetForNewDocument(message: "Nytt belte med samme farger")
    }

    private func resetForNewDocument(message: String) {
        currentDocumentURL = nil
        statusMessage = message
        hasUnsavedChanges = false
        resetHistory()
    }

    func clearOutline() {
        guard canEditPattern else { return }
        guard !document.outlineCells.isEmpty else { return }
        beginUndoStep()
        document.outlineCells.removeAll()
        touch()
        commitUndoStep()
        statusMessage = "Fjernet ytterkant"
    }

    func autoDetectOutline() {
        guard canEditPattern else { return }
        let paintedCells = Set(document.cells.keys)
        guard !paintedCells.isEmpty else { return }

        var borderCells = Set<GridCoordinate>()
        let offsets = [(0, 1), (0, -1), (1, 0), (-1, 0)]

        for cell in paintedCells {
            let isBorder = offsets.contains { dx, dy in
                let neighbor = GridCoordinate(x: cell.x + dx, y: cell.y + dy)
                let outsideGrid = neighbor.x < 0 || neighbor.x >= document.width ||
                                  neighbor.y < 0 || neighbor.y >= document.height
                return outsideGrid || !paintedCells.contains(neighbor)
            }
            if isBorder {
                borderCells.insert(cell)
            }
        }

        guard !borderCells.isEmpty else { return }
        beginUndoStep()
        document.outlineCells = borderCells
        touch()
        commitUndoStep()
        statusMessage = "Ytterkant funnet automatisk"
    }

    func undo() {
        guard let snapshot = undoStack.popLast() else { return }
        activeHistorySnapshot = nil
        activeHistoryDidChange = false
        redoStack.append(historySnapshot())
        restoreHistorySnapshot(snapshot)
        updateHistoryAvailability()
        statusMessage = "Angret siste endring"
    }

    func redo() {
        guard let snapshot = redoStack.popLast() else { return }
        activeHistorySnapshot = nil
        activeHistoryDidChange = false
        undoStack.append(historySnapshot())
        trimUndoStack()
        restoreHistorySnapshot(snapshot)
        updateHistoryAvailability()
        statusMessage = "Gjorde om siste angring"
    }

    func markSaved(to url: URL? = nil, message: String? = nil) {
        if let url {
            currentDocumentURL = url
            rememberExternalFile(url)
            statusMessage = message ?? Self.savedMessage(for: url)
        } else {
            statusMessage = message ?? "Lagret"
        }
        hasUnsavedChanges = false
    }

    private static func savedMessage(for url: URL) -> String {
        let path = url.path
        if path.contains("/Mobile Documents/com~apple~CloudDocs/") {
            return "Lagret til iCloud Drive"
        }
        if path.contains("/Mobile Documents/") {
            return "Lagret til app-container (kun synlig med appen installert)"
        }
        return "Lagret lokalt"
    }

    private func transformSelection(_ transform: (GridCoordinate, GridBounds) -> GridCoordinate) {
        guard canEditPattern else { return }
        guard let bounds = selection.bounds else { return }
        let snapshot = selectedPaintedCells()
        guard !snapshot.isEmpty else { return }
        beginUndoStep()
        clearCells(in: selection)

        var newSelection = Set<GridCoordinate>()
        for (coordinate, swatchID) in snapshot {
            let target = transform(coordinate, bounds)
            guard contains(target), isWithinPatternArea(target) else { continue }
            document.cells[target] = swatchID
            newSelection.insert(target)
        }

        selection = newSelection
        touch()
        commitUndoStep()
    }

    private func beginPatternMove(at coordinate: GridCoordinate) {
        guard canEditPattern else { return }
        guard let bounds = patternContentBounds else {
            statusMessage = "Ingen ruter å flytte"
            return
        }

        patternMoveSnapshot = PatternMoveSnapshot(
            start: coordinate,
            bounds: bounds,
            cells: document.cells,
            outlineCells: document.outlineCells,
            selection: selection
        )
        patternMoveAppliedOffset = GridCoordinate(x: 0, y: 0)
        patternMovePreviewOffset = GridCoordinate(x: 0, y: 0)
        statusMessage = "Flytter mønster"
    }

    private func updatePatternMove(to coordinate: GridCoordinate) {
        guard canEditPattern else { return }
        guard let snapshot = patternMoveSnapshot else { return }

        let requestedOffset = GridCoordinate(
            x: coordinate.x - snapshot.start.x,
            y: coordinate.y - snapshot.start.y
        )
        let offset = clampedMoveOffset(requestedOffset, for: snapshot.bounds)
        guard offset != patternMoveAppliedOffset else {
            if offset != requestedOffset {
                statusMessage = "Kanten er nådd"
            }
            return
        }

        patternMoveAppliedOffset = offset
        patternMovePreviewOffset = offset
        statusMessage = "Flyttet mønster \(offset.x), \(offset.y)"
    }

    private func commitPatternMove() {
        guard canEditPattern else { return }
        guard let snapshot = patternMoveSnapshot else { return }
        let offset = patternMovePreviewOffset
        guard offset != GridCoordinate(x: 0, y: 0) else { return }

        beginUndoStep()
        document.cells = snapshot.cells.reduce(into: [:]) { movedCells, entry in
            movedCells[entry.key.offsetBy(x: offset.x, y: offset.y)] = entry.value
        }
        document.outlineCells = Set(snapshot.outlineCells.map { $0.offsetBy(x: offset.x, y: offset.y) })
        selection = Set(snapshot.selection.map { $0.offsetBy(x: offset.x, y: offset.y) }.filter(contains))
        touch()
        commitUndoStep()
    }

    // MARK: - Flytt markering (dra med finger/Apple Pencil)

    /// Starter en dra-flytting av de markerte rutene. Tas et øyeblikksbilde av
    /// markeringen og innholdet i den, slik at `updateSelectionMove` kan vise en
    /// live forhåndsvisning og `commitSelectionMove` kan påføre forflytningen i
    /// ett angre-steg.
    private func beginSelectionMove(at coordinate: GridCoordinate) {
        guard canEditPattern else { return }
        guard let bounds = selection.bounds else {
            statusMessage = "Ingen markering å flytte"
            return
        }

        selectionMoveSnapshot = SelectionMoveSnapshot(
            start: coordinate,
            bounds: bounds,
            selection: selection,
            cells: selectedPaintedCells()
        )
        isMovingSelection = true
        selectionMovePreviewOffset = GridCoordinate(x: 0, y: 0)
        statusMessage = "Flytter markering"
    }

    private func updateSelectionMove(to coordinate: GridCoordinate) {
        guard canEditPattern else { return }
        guard let snapshot = selectionMoveSnapshot else { return }

        let requestedOffset = GridCoordinate(
            x: coordinate.x - snapshot.start.x,
            y: coordinate.y - snapshot.start.y
        )
        let offset = clampedMoveOffset(requestedOffset, for: snapshot.bounds)
        guard offset != selectionMovePreviewOffset else {
            if offset != requestedOffset {
                statusMessage = "Kanten er nådd"
            }
            return
        }

        selectionMovePreviewOffset = offset
        statusMessage = "Flyttet markering \(offset.x), \(offset.y)"
    }

    private func commitSelectionMove() {
        guard canEditPattern else { return }
        guard let snapshot = selectionMoveSnapshot else { return }
        let offset = selectionMovePreviewOffset
        guard offset != GridCoordinate(x: 0, y: 0) else { return }

        beginUndoStep()
        for coordinate in snapshot.cells.keys {
            document.cells[coordinate] = nil
        }
        for (coordinate, swatchID) in snapshot.cells {
            let moved = coordinate.offsetBy(x: offset.x, y: offset.y)
            guard contains(moved) else { continue }
            document.cells[moved] = swatchID
        }
        selection = Set(snapshot.selection.map { $0.offsetBy(x: offset.x, y: offset.y) }.filter(contains))
        touch()
        commitUndoStep()
    }

    private var patternContentBounds: GridBounds? {
        (Array(document.cells.keys) + Array(document.outlineCells)).bounds
    }

    private func clampedMoveOffset(_ offset: GridCoordinate, for bounds: GridBounds) -> GridCoordinate {
        let minX = -bounds.minX
        let maxX = document.width - 1 - bounds.maxX
        let minY = -bounds.minY
        let maxY = document.height - 1 - bounds.maxY

        return GridCoordinate(
            x: min(max(offset.x, minX), maxX),
            y: min(max(offset.y, minY), maxY)
        )
    }

    private func selectedPaintedCells() -> [GridCoordinate: UUID] {
        selection.reduce(into: [:]) { partialResult, coordinate in
            if let swatchID = document.cells[coordinate] {
                partialResult[coordinate] = swatchID
            }
        }
    }

    private var canEditPattern: Bool {
        !document.isProtected
    }

    private func nextSewingCell() -> GridCoordinate? {
        guard document.isProtected, let progress = document.sewingProgress else { return nil }
        let traversal = sewingTraversal(from: progress.startCorner)
        guard let currentIndex = traversal.firstIndex(of: progress.current) else {
            return traversal.first
        }
        let nextIndex = traversal.index(after: currentIndex)
        guard nextIndex < traversal.endIndex else { return nil }
        return traversal[nextIndex]
    }

    private func nextSewingLineStart() -> GridCoordinate? {
        guard document.isProtected, let progress = document.sewingProgress else { return nil }
        let traversal = sewingTraversal(from: progress.startCorner)
        guard let currentIndex = traversal.firstIndex(of: progress.current) else {
            return traversal.first
        }

        for coordinate in traversal[traversal.index(after: currentIndex)...] where coordinate.y != progress.current.y {
            return coordinate
        }

        return nil
    }

    private func clipboardSnapshotForSelection() -> [GridCoordinate: UUID] {
        guard let bounds = selection.bounds else { return [:] }

        return selection.reduce(into: [:]) { partialResult, coordinate in
            guard let swatchID = document.cells[coordinate] else { return }
            partialResult[GridCoordinate(x: coordinate.x - bounds.minX, y: coordinate.y - bounds.minY)] = swatchID
        }
    }

    private func clearCells(in coordinates: Set<GridCoordinate>) {
        for coordinate in coordinates {
            document.cells.removeValue(forKey: coordinate)
        }
    }

    private func requestFill(at coordinate: GridCoordinate) {
        lastTouchedCoordinate = coordinate
        let targets = fillTargets(from: coordinate).filter { document.cells[$0] != selectedSwatchID }
        guard !targets.isEmpty else {
            statusMessage = "Området har allerede valgt farge"
            return
        }

        if targets.count > 100 {
            pendingFillConfirmation = PendingFillConfirmation(targets: targets, swatchID: selectedSwatchID)
        } else {
            applyFill(targets: targets, swatchID: selectedSwatchID)
        }
    }

    private func applyFill(targets: [GridCoordinate], swatchID: UUID) {
        beginUndoStep()
        for coordinate in targets {
            document.cells[coordinate] = swatchID
        }

        selection.removeAll()
        touch()
        commitUndoStep()
        statusMessage = "Fylte \(targets.count) ruter"
    }

    private func fillTargets(from start: GridCoordinate) -> [GridCoordinate] {
        guard contains(start) else { return [] }

        let startSwatchID = document.cells[start]
        var visited = Set<GridCoordinate>()
        var targets: [GridCoordinate] = []
        var queue = [start]
        var queueIndex = 0

        func canFill(_ coordinate: GridCoordinate) -> Bool {
            guard contains(coordinate) else { return false }
            if let startSwatchID {
                return document.cells[coordinate] == startSwatchID
            }
            return document.cells[coordinate] == nil
        }

        while queueIndex < queue.count {
            let coordinate = queue[queueIndex]
            queueIndex += 1

            guard !visited.contains(coordinate), canFill(coordinate) else { continue }
            visited.insert(coordinate)
            targets.append(coordinate)
            guard !document.outlineCells.contains(coordinate) else { continue }

            queue.append(GridCoordinate(x: coordinate.x + 1, y: coordinate.y))
            queue.append(GridCoordinate(x: coordinate.x - 1, y: coordinate.y))
            queue.append(GridCoordinate(x: coordinate.x, y: coordinate.y + 1))
            queue.append(GridCoordinate(x: coordinate.x, y: coordinate.y - 1))
        }

        return targets
    }

    private func selectRectangle(from start: GridCoordinate, to end: GridCoordinate) {
        let minX = min(start.x, end.x)
        let maxX = max(start.x, end.x)
        let minY = min(start.y, end.y)
        let maxY = max(start.y, end.y)

        var coordinates = Set<GridCoordinate>()
        for y in minY...maxY {
            for x in minX...maxX {
                let coordinate = GridCoordinate(x: x, y: y)
                guard contains(coordinate) else { continue }
                guard isWithinPatternArea(coordinate) else { continue }
                coordinates.insert(coordinate)
            }
        }

        selection = coordinates
        lastTouchedCoordinate = end
        statusMessage = "\(selection.count) markert"
    }

    private func contains(_ coordinate: GridCoordinate) -> Bool {
        coordinate.x >= 0 && coordinate.x < document.width && coordinate.y >= 0 && coordinate.y < document.height
    }

    private func touch() {
        document.updatedAt = Date()
        hasUnsavedChanges = true
        if activeHistorySnapshot != nil {
            activeHistoryDidChange = true
        }
    }

    private func addOutlineLine(from start: GridCoordinate, to end: GridCoordinate) {
        let coordinates = coordinatesOnLine(from: start, to: end).filter(contains)
        guard coordinates.contains(where: { !document.outlineCells.contains($0) }) else { return }

        beginUndoStep()
        for coordinate in coordinates {
            document.outlineCells.insert(coordinate)
        }
        selection.removeAll()
        touch()
        statusMessage = activePatternArea == nil ? "Tegn en lukket ytterkant" : "Ytterkant"
    }

    private func beginUndoStep() {
        guard activeHistorySnapshot == nil else { return }
        activeHistorySnapshot = historySnapshot()
        activeHistoryDidChange = false
    }

    private func commitUndoStep() {
        guard let snapshot = activeHistorySnapshot else { return }
        activeHistorySnapshot = nil
        guard activeHistoryDidChange else {
            activeHistoryDidChange = false
            return
        }

        undoStack.append(snapshot)
        trimUndoStack()
        redoStack.removeAll()
        activeHistoryDidChange = false
        updateHistoryAvailability()
    }

    private func historySnapshot() -> PatternHistorySnapshot {
        PatternHistorySnapshot(
            document: document,
            selection: selection,
            selectedSwatchID: selectedSwatchID
        )
    }

    private func restoreHistorySnapshot(_ snapshot: PatternHistorySnapshot) {
        document = snapshot.document
        document.updatedAt = Date()
        selection = snapshot.selection
        selectedSwatchID = document.palette.contains(where: { $0.id == snapshot.selectedSwatchID })
            ? snapshot.selectedSwatchID
            : document.palette.first?.id ?? selectedSwatchID
        pendingFillConfirmation = nil
        patternMoveSnapshot = nil
        patternMovePreviewOffset = GridCoordinate(x: 0, y: 0)
        patternMoveAppliedOffset = GridCoordinate(x: 0, y: 0)
        hasUnsavedChanges = true
    }

    private func resetHistory() {
        undoStack.removeAll()
        redoStack.removeAll()
        activeHistorySnapshot = nil
        activeHistoryDidChange = false
        updateHistoryAvailability()
    }

    private func trimUndoStack() {
        if undoStack.count > maximumHistoryDepth {
            undoStack.removeFirst(undoStack.count - maximumHistoryDepth)
        }
    }

    private func updateHistoryAvailability() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    private func coordinatesOnLine(from start: GridCoordinate, to end: GridCoordinate) -> [GridCoordinate] {
        var coordinates: [GridCoordinate] = []
        var x = start.x
        var y = start.y
        let dx = abs(end.x - start.x)
        let dy = -abs(end.y - start.y)
        let stepX = start.x < end.x ? 1 : -1
        let stepY = start.y < end.y ? 1 : -1
        var error = dx + dy

        while true {
            coordinates.append(GridCoordinate(x: x, y: y))
            guard x != end.x || y != end.y else { break }
            let doubledError = 2 * error
            if doubledError >= dy {
                error += dy
                x += stepX
            }
            if doubledError <= dx {
                error += dx
                y += stepY
            }
        }

        return coordinates
    }

    private func writeDocument(to url: URL) throws {
        let isAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if isAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let data = try encoder.encode(document)
        try data.write(to: url, options: .atomic)
    }

    private var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var stomacherDocumentsDirectory: URL {
        let directory = documentsDirectory.appendingPathComponent("Stomacher", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func defaultExportDirectory() throws -> PreparedDirectory {
        if let saveDirectoryOverride {
            return try prepareDirectory(at: saveDirectoryOverride)
        }

        if let containerURL = FileManager.default.url(forUbiquityContainerIdentifier: nil) {
            logger.info("iCloud container URL: \(containerURL.path, privacy: .public)")
            let dir = try prepareDirectory(at: containerURL.appendingPathComponent("Documents", isDirectory: true))
            logger.info("Using iCloud Documents directory: \(dir.url.path, privacy: .public)")
            return dir
        }

        logger.warning("iCloud container not available — falling back to local Documents/Stomacher")
        return try prepareDirectory(at: documentsDirectory.appendingPathComponent("Stomacher", isDirectory: true))
    }

    private func prepareDirectory(at url: URL) throws -> PreparedDirectory {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)

        if exists, isDirectory.boolValue {
            return PreparedDirectory(url: url, wasCreated: false)
        }

        if exists {
            throw CocoaError(.fileWriteFileExists)
        }

        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return PreparedDirectory(url: url, wasCreated: true)
    }

    private func uniqueFileURL(in directory: URL, filename: String) -> URL {
        let baseURL = directory.appendingPathComponent(filename)
        guard FileManager.default.fileExists(atPath: baseURL.path) else {
            return baseURL
        }

        let fileExtension = baseURL.pathExtension
        let baseName = baseURL.deletingPathExtension().lastPathComponent

        for index in 2...999 {
            let candidateName = fileExtension.isEmpty
                ? "\(baseName) \(index)"
                : "\(baseName) \(index).\(fileExtension)"
            let candidateURL = directory.appendingPathComponent(candidateName)
            if !FileManager.default.fileExists(atPath: candidateURL.path) {
                return candidateURL
            }
        }

        return directory.appendingPathComponent("\(baseName) \(UUID().uuidString).\(fileExtension)")
    }

    private func normalizeCurrentPalette() {
        document.palette = PatternPalette.normalizedSwatches(document.palette)

        if document.paletteName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            document.paletteName = PatternPalette.standardName
        }

        if !palettes.contains(where: { $0.id == document.paletteID }) && document.paletteID == PatternPalette.standardID {
            document.paletteName = PatternPalette.standardName
        }
    }

    private func persistCustomPalettes() {
        do {
            let data = try encoder.encode(customPalettes)
            UserDefaults.standard.set(data, forKey: customPalettesKey)
        } catch {
            statusMessage = "Kunne ikke lagre paletter: \(error.localizedDescription)"
        }
    }

    private static func loadCustomPalettes(key: String) -> [PatternPalette] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        let decoder = JSONDecoder()
        guard let palettes = try? decoder.decode([PatternPalette].self, from: data) else { return [] }

        return palettes
            .filter { !$0.isBuiltIn }
            .map { PatternPalette(id: $0.id, name: $0.name, swatches: PatternPalette.normalizedSwatches($0.swatches)) }
    }
}

private struct PatternMoveSnapshot {
    var start: GridCoordinate
    var bounds: GridBounds
    var cells: [GridCoordinate: UUID]
    var outlineCells: Set<GridCoordinate>
    var selection: Set<GridCoordinate>
}

private struct SelectionMoveSnapshot {
    var start: GridCoordinate
    var bounds: GridBounds
    var selection: Set<GridCoordinate>
    var cells: [GridCoordinate: UUID]
}

private struct PatternHistorySnapshot {
    var document: PatternDocument
    var selection: Set<GridCoordinate>
    var selectedSwatchID: UUID
}

private struct PreparedDirectory {
    var url: URL
    var wasCreated: Bool
}

/// Leser bare id-en, for å sjekke hvilket mønster en fil inneholder.
private struct StoredDocumentID: Decodable {
    var id: UUID
}

struct SavedPatternFile: Identifiable {
    var id: URL { url }
    let url: URL
    let modifiedAt: Date
    /// Usann for filer som bare ligger i iCloud; nedlasting startes når listen leses.
    let isDownloaded: Bool
    /// Mappenavnet for filer utenfor appens mapper (f.eks. i Filer); nil for appens egne.
    var location: String? = nil

    var displayName: String {
        url.deletingPathExtension().lastPathComponent
    }
}
