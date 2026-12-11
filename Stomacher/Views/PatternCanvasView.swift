import SwiftUI
import UIKit

struct PatternCanvasView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: PatternStore
    @State private var pinchStartZoom: CGFloat?
    @State private var liveZoomScale: CGFloat = 1
    @State private var isPinching = false
    @State private var toolWheelPoint: CGPoint?

    private var baseCellSize: CGFloat { 18 }
    private var cellSize: CGFloat { baseCellSize * store.zoom }
    private var canvasSize: CGSize {
        CGSize(width: CGFloat(store.document.width) * cellSize, height: CGFloat(store.document.height) * cellSize)
    }
    private var canvasBackground: Color {
        colorScheme == .dark ? Color(white: 0.68) : Color(uiColor: .systemBackground)
    }
    private var workspaceBackground: Color {
        colorScheme == .dark ? Color(white: 0.42) : Color(uiColor: .secondarySystemBackground)
    }
    private var minorGridColor: Color {
        colorScheme == .dark ? .black.opacity(0.16) : .secondary.opacity(0.18)
    }
    private var majorGridColor: Color {
        colorScheme == .dark ? .black.opacity(0.34) : .secondary.opacity(0.36)
    }
    private var supportsApplePencilEditing: Bool {
        EditingInputSupport.supportsApplePencilEditing
    }

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                // Mønsteret tegnes i en CATiledLayer (se `PatternTiledView`), ikke i en
                // SwiftUI-Canvas. En Canvas på størrelse med hele arket rasteriseres på
                // nytt mens den flyttes i ScrollView-en, og det var det som hakket ved
                // panorering. Flisene tegnes én gang per endring og flyttes bare ved scrolling.
                PatternTiledCanvas(snapshot: makeRenderSnapshot())
                    .frame(width: canvasSize.width, height: canvasSize.height)

                DrawInputOverlay(
                    store: store,
                    cellSize: cellSize,
                    isEnabled: isDrawInputEnabled,
                    usesApplePencilOnly: usesPencilOnlyInput,
                    onFingerTap: isToolWheelAvailable ? { toolWheelPoint = $0 } : nil
                )
                .frame(width: canvasSize.width, height: canvasSize.height)

                // Ligger i samme koordinatsystem som trykket, så ringen havner under fingeren.
                if let toolWheelPoint, isToolWheelAvailable {
                    ToolWheelView(store: store, center: toolWheelPoint, close: { self.toolWheelPoint = nil })
                        .frame(width: canvasSize.width, height: canvasSize.height)
                }

                SewingAutoScrollView(
                    coordinate: store.sewingCurrentCoordinate,
                    cellSize: cellSize,
                    contentPadding: 24
                )
                .frame(width: 1, height: 1)
            }
            .scaleEffect(liveZoomScale, anchor: .topLeading)
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(workspaceBackground)
        .onChange(of: isToolWheelAvailable) { toolWheelPoint = nil }
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { value in
                    let baseZoom = pinchStartZoom ?? store.zoom
                    pinchStartZoom = baseZoom
                    isPinching = true
                    let proposedZoom = min(2.4, max(0.45, baseZoom * value))
                    // Under selve klypebevegelsen skalerer vi bare visuelt med
                    // `.scaleEffect` i stedet for å skrive til `store.zoom`, så
                    // mønsteret ikke tegnes på nytt for hver gest-oppdatering.
                    liveZoomScale = proposedZoom / baseZoom
                }
                .onEnded { value in
                    let baseZoom = pinchStartZoom ?? store.zoom
                    store.zoom = min(2.4, max(0.45, baseZoom * value))
                    pinchStartZoom = nil
                    liveZoomScale = 1
                    isPinching = false
                }
        )
    }

    private var isDrawInputEnabled: Bool {
        guard !isPinching else { return false }

        if store.document.isProtected {
            if EditingInputSupport.isRunningOnMac {
                return store.document.sewingProgress != nil
            }

            return supportsApplePencilEditing && store.usesApplePencilForEditing && store.document.sewingProgress != nil
        }

        return store.tool != .hand || store.moveMode == .pattern
    }

    private var isToolWheelAvailable: Bool {
        supportsApplePencilEditing && store.usesApplePencilForEditing && store.usesFingerToolWheel && !store.document.isProtected
    }

    private var usesPencilOnlyInput: Bool {
        supportsApplePencilEditing && (store.usesApplePencilForEditing || store.document.isProtected)
    }

    /// Samler alt som skal tegnes i en uforanderlig verdi, slik at flisene kan
    /// tegnes på bakgrunnstråder uten å røre `store`.
    private func makeRenderSnapshot() -> PatternRenderSnapshot {
        let traits = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        func cg(_ color: Color) -> CGColor { UIColor(color).resolvedColor(with: traits).cgColor }

        let document = store.document
        let patternArea = store.activePatternArea
        let offset = store.patternMovePreviewOffset
        let movingSelection = store.isMovingSelection
        let selectionMoveOffset = store.selectionMovePreviewOffset

        var coordinatesBySwatchID: [UUID: [GridCoordinate]] = [:]
        for (coordinate, swatchID) in document.cells {
            guard patternArea?.insideCells.contains(coordinate) ?? true else { continue }
            let cellOffset = (movingSelection && store.selection.contains(coordinate)) ? selectionMoveOffset : offset
            coordinatesBySwatchID[swatchID, default: []].append(coordinate.offsetBy(x: cellOffset.x, y: cellOffset.y))
        }
        let cellGroups = document.palette.compactMap { swatch -> PatternRenderSnapshot.CellGroup? in
            guard let coordinates = coordinatesBySwatchID[swatch.id] else { return nil }
            return PatternRenderSnapshot.CellGroup(color: cg(swatch.color), coordinates: coordinates)
        }

        var outsideCells: [GridCoordinate] = []
        if let patternArea {
            if offset.x == 0 && offset.y == 0 {
                outsideCells = Array(patternArea.outsideCells)
            } else {
                // Forskyvningen kan avdekke randceller som ikke finnes i `outsideCells`.
                for y in 0..<document.height {
                    for x in 0..<document.width {
                        let coordinate = GridCoordinate(x: x, y: y)
                        guard !patternArea.insideCells.contains(coordinate.offsetBy(x: -offset.x, y: -offset.y)) else { continue }
                        outsideCells.append(coordinate)
                    }
                }
            }
        }

        var outline: PatternRenderSnapshot.Outline?
        if document.hasCustomOutline {
            var path = Path()
            if let patternArea {
                for coordinate in document.outlineCells {
                    let rect = cellRect(coordinate.offsetBy(x: offset.x, y: offset.y))
                    let inside = patternArea.insideCells
                    if !inside.contains(coordinate.offsetBy(x: 0, y: -1)) {
                        path.move(to: CGPoint(x: rect.minX, y: rect.minY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                    }
                    if !inside.contains(coordinate.offsetBy(x: 1, y: 0)) {
                        path.move(to: CGPoint(x: rect.maxX, y: rect.minY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                    }
                    if !inside.contains(coordinate.offsetBy(x: 0, y: 1)) {
                        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY)); path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                    }
                    if !inside.contains(coordinate.offsetBy(x: -1, y: 0)) {
                        path.move(to: CGPoint(x: rect.minX, y: rect.maxY)); path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
                    }
                }
                outline = .init(path: path.cgPath, color: cg(.red), lineWidth: max(2, cellSize * 0.16))
            } else {
                let inset = max(1, cellSize * 0.08)
                for coordinate in document.outlineCells {
                    let rect = cellRect(coordinate.offsetBy(x: offset.x, y: offset.y)).insetBy(dx: inset, dy: inset)
                    path.addPath(Path(roundedRect: rect, cornerRadius: 2))
                }
                outline = .init(path: path.cgPath, color: cg(.orange), lineWidth: max(2, cellSize * 0.16))
            }
        }

        let selectionDisplayOffset = movingSelection ? selectionMoveOffset : offset
        let templates = CellSymbolTemplates(cellSize: cellSize)

        return PatternRenderSnapshot(
            cellSize: cellSize,
            width: document.width,
            height: document.height,
            gridBlockSize: max(1, document.gridBlockSize),
            technique: document.technique,
            canvasBackground: cg(canvasBackground),
            minorGrid: cg(minorGridColor),
            majorGrid: cg(majorGridColor),
            outsideCells: outsideCells,
            outsideColor: document.hideUnusedArea ? nil : cg(colorScheme == .dark ? .black.opacity(0.16) : .black.opacity(0.07)),
            hiddenColor: document.hideUnusedArea ? cg(workspaceBackground) : nil,
            cellGroups: cellGroups,
            beadPath: templates.beadPath.cgPath,
            beadHighlightPath: templates.beadHighlightPath.cgPath,
            crossStitchPath: templates.crossStitchPath.cgPath,
            satinStitchPath: templates.satinStitchPath.cgPath,
            beadStroke: cg(.black.opacity(0.22)),
            beadHighlight: cg(.white.opacity(0.28)),
            passedCells: store.sewingPassedCells.map { $0.offsetBy(x: offset.x, y: offset.y) },
            passedColor: cg(Color.gray.opacity(0.72)),
            outline: outline,
            selection: store.selection.map { $0.offsetBy(x: selectionDisplayOffset.x, y: selectionDisplayOffset.y) },
            selectionColor: cg(.blue),
            sewingCurrent: store.sewingCurrentCoordinate.map { $0.offsetBy(x: offset.x, y: offset.y) },
            sewingCurrentColor: cg(.yellow)
        )
    }

    private func cellRect(_ coordinate: GridCoordinate) -> CGRect {
        CGRect(x: CGFloat(coordinate.x) * cellSize, y: CGFloat(coordinate.y) * cellSize, width: cellSize, height: cellSize)
    }
}

/// Ring med de mest brukte verktøyene rundt et fingertrykk (Pencil-modus).
/// Fargeknappen bytter til en ring med paletten. Lukkes ved valg eller trykk utenfor.
private struct ToolWheelView: View {
    @ObservedObject var store: PatternStore
    var center: CGPoint
    var close: () -> Void

    @State private var showsColors = false

    private let buttonSize: CGFloat = 54
    private static let tools: [CanvasTool] = [.paint, .erase, .fill, .select, .pipette]

    private struct Item {
        var title: String
        var systemImage: String?
        var color: Color?
        var isSelected: Bool
        var isEnabled = true
        var closesWheel = true
        var action: () -> Void
    }

    private var toolItems: [Item] {
        Self.tools.map { tool in
            Item(title: tool.title, systemImage: tool.systemImage, isSelected: store.tool == tool) {
                store.tool = tool
            }
        } + [
            Item(title: "Farge", systemImage: "paintpalette", color: store.selectedSwatch?.color, isSelected: false, closesWheel: false) {
                showsColors = true
            },
            Item(title: "Fjern markering", systemImage: "xmark.circle", isSelected: false, isEnabled: !store.selection.isEmpty) {
                store.clearSelection()
            },
            Item(title: "Angre", systemImage: "arrow.uturn.backward", isSelected: false, isEnabled: store.canUndo) { store.undo() },
            Item(title: "Gjør om", systemImage: "arrow.uturn.forward", isSelected: false, isEnabled: store.canRedo) { store.redo() }
        ]
    }

    private var colorItems: [Item] {
        store.document.palette.map { swatch in
            Item(title: swatch.name, color: swatch.color, isSelected: store.selectedSwatchID == swatch.id) {
                // Som i paletten i sidepanelet: Fyll inn beholdes, ellers byttes det til Tegn.
                store.selectedSwatchID = swatch.id
                if store.tool != .fill {
                    store.tool = .paint
                }
            }
        }
    }

    var body: some View {
        let items = showsColors ? colorItems : toolItems
        // Ringen vokser med antall knapper, så mange farger ikke overlapper.
        let radius = max(88, CGFloat(items.count) * (buttonSize + 8) / (2 * .pi))
        let diameter = (radius + buttonSize / 2 + 8) * 2
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: close)

            Circle()
                .fill(Color.primary.opacity(0.06))
                .frame(width: diameter, height: diameter)
                .position(center)
                .allowsHitTesting(false)

            if showsColors {
                wheelButton(Item(title: "Tilbake", systemImage: "chevron.backward", isSelected: false, closesWheel: false) {
                    showsColors = false
                })
                .position(center)
            }

            // Egen identitet per ring, så knappene byttes ut i stedet for å gli mellom plassene.
            ZStack {
                ForEach(items.indices, id: \.self) { index in
                    let angle = -Double.pi / 2 + 2 * Double.pi * Double(index) / Double(items.count)
                    wheelButton(items[index])
                        .position(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                }
            }
            .id(showsColors)
            .transaction { $0.animation = nil }
        }
    }

    private func wheelButton(_ item: Item) -> some View {
        Button {
            item.action()
            if item.closesWheel { close() }
        } label: {
            ZStack {
                Circle().fill(
                    item.systemImage == nil
                        ? (item.color ?? .clear).opacity(0.9)
                        : item.isSelected ? Color.accentColor.opacity(0.8) : Color(uiColor: .systemBackground).opacity(0.55)
                )
                Circle().stroke(item.isSelected && item.systemImage == nil ? Color.primary : Color.primary.opacity(0.15),
                                lineWidth: item.isSelected && item.systemImage == nil ? 3 : 1)
                if let systemImage = item.systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(item.isSelected ? Color.white : Color.primary)
                }
                if item.systemImage != nil, let color = item.color {
                    // Fargeknappen viser valgt farge som en prikk.
                    Circle().fill(color).frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Color.primary.opacity(0.3), lineWidth: 1))
                        .offset(x: 16, y: 16)
                }
            }
            .frame(width: buttonSize, height: buttonSize)
        }
        .buttonStyle(.plain)
        .disabled(!item.isEnabled)
        .opacity(item.isEnabled ? 1 : 0.4)
        .accessibilityLabel(item.title)
    }
}

/// Alt som trengs for å tegne arbeidsflaten. Bare uforanderlige verdier
/// (CGColor/CGPath endres ikke etter at de er laget), så den kan leses fra
/// flistrådene.
struct PatternRenderSnapshot: @unchecked Sendable {
    struct CellGroup {
        var color: CGColor
        var coordinates: [GridCoordinate]
    }

    struct Outline {
        var path: CGPath
        var color: CGColor
        var lineWidth: CGFloat
    }

    var cellSize: CGFloat
    var width: Int
    var height: Int
    var gridBlockSize: Int
    var technique: PatternTechnique
    var canvasBackground: CGColor
    var minorGrid: CGColor
    var majorGrid: CGColor
    var outsideCells: [GridCoordinate]
    var outsideColor: CGColor?
    var hiddenColor: CGColor?
    var cellGroups: [CellGroup]
    var beadPath: CGPath
    var beadHighlightPath: CGPath
    var crossStitchPath: CGPath
    var satinStitchPath: CGPath
    var beadStroke: CGColor
    var beadHighlight: CGColor
    var passedCells: [GridCoordinate]
    var passedColor: CGColor
    var outline: Outline?
    var selection: [GridCoordinate]
    var selectionColor: CGColor
    var sewingCurrent: GridCoordinate?
    var sewingCurrentColor: CGColor

    /// Tegner bare rutene som berører `clip` (én flis). Rekkefølgen er den samme
    /// som den gamle Canvas-tegningen: bakgrunn, utenfor ytterkant, ruter,
    /// sydde ruter, rutenett, skjult område, ytterkant, markering, gjeldende sting.
    func draw(in ctx: CGContext, clip: CGRect) {
        let size = cellSize
        let minX = Int((clip.minX / size).rounded(.down)) - 1
        let maxX = Int((clip.maxX / size).rounded(.up)) + 1
        let minY = Int((clip.minY / size).rounded(.down)) - 1
        let maxY = Int((clip.maxY / size).rounded(.up)) + 1
        func isVisible(_ c: GridCoordinate) -> Bool { c.x >= minX && c.x <= maxX && c.y >= minY && c.y <= maxY }
        func rect(_ c: GridCoordinate) -> CGRect {
            CGRect(x: CGFloat(c.x) * size, y: CGFloat(c.y) * size, width: size, height: size)
        }
        func fillCells(_ cells: [GridCoordinate], color: CGColor) {
            for c in cells where isVisible(c) { ctx.addRect(rect(c)) }
            ctx.setFillColor(color)
            ctx.fillPath()
        }

        ctx.setFillColor(canvasBackground)
        ctx.fill(clip)

        if let outsideColor { fillCells(outsideCells, color: outsideColor) }

        // Ruter
        let highlight = CGMutablePath()
        for group in cellGroups {
            let path = CGMutablePath()
            for c in group.coordinates where isVisible(c) {
                let transform = CGAffineTransform(translationX: CGFloat(c.x) * size, y: CGFloat(c.y) * size)
                switch technique {
                case .beads:
                    path.addPath(beadPath, transform: transform)
                    highlight.addPath(beadHighlightPath, transform: transform)
                case .crossStitches:
                    path.addPath(crossStitchPath, transform: transform)
                case .satinStitch:
                    path.addPath(satinStitchPath, transform: transform)
                }
            }
            guard !path.isEmpty else { continue }
            switch technique {
            case .beads:
                ctx.addPath(path); ctx.setFillColor(group.color); ctx.fillPath()
                ctx.addPath(path); ctx.setStrokeColor(beadStroke); ctx.setLineWidth(max(0.7, size * 0.045)); ctx.strokePath()
            case .crossStitches:
                ctx.addPath(path); ctx.setStrokeColor(group.color); ctx.setLineWidth(max(1.5, size * 0.2)); ctx.strokePath()
            case .satinStitch:
                ctx.addPath(path); ctx.setFillColor(group.color); ctx.fillPath()
            }
        }
        if technique == .beads, !highlight.isEmpty {
            ctx.addPath(highlight); ctx.setStrokeColor(beadHighlight); ctx.setLineWidth(max(0.8, size * 0.075)); ctx.strokePath()
        }

        if !passedCells.isEmpty { fillCells(passedCells, color: passedColor) }

        // Rutenett, bare linjene i flisen
        let x0 = max(0, minX), x1 = min(width, maxX)
        let y0 = max(0, minY), y1 = min(height, maxY)
        let top = CGFloat(y0) * size, bottom = CGFloat(y1) * size
        let left = CGFloat(x0) * size, right = CGFloat(x1) * size
        if x0 <= x1 && y0 <= y1 {
            for major in [false, true] {
                for x in x0...x1 where !major || x % gridBlockSize == 0 {
                    ctx.move(to: CGPoint(x: CGFloat(x) * size, y: top)); ctx.addLine(to: CGPoint(x: CGFloat(x) * size, y: bottom))
                }
                for y in y0...y1 where !major || y % gridBlockSize == 0 {
                    ctx.move(to: CGPoint(x: left, y: CGFloat(y) * size)); ctx.addLine(to: CGPoint(x: right, y: CGFloat(y) * size))
                }
                ctx.setStrokeColor(major ? majorGrid : minorGrid)
                ctx.setLineWidth(major ? 1 : 0.6)
                ctx.strokePath()
            }
        }

        if let hiddenColor { fillCells(outsideCells, color: hiddenColor) }

        if let outline {
            ctx.addPath(outline.path); ctx.setStrokeColor(outline.color); ctx.setLineWidth(outline.lineWidth); ctx.strokePath()
        }

        if !selection.isEmpty {
            for c in selection where isVisible(c) {
                ctx.addPath(Path(roundedRect: rect(c).insetBy(dx: 1.5, dy: 1.5), cornerRadius: 2).cgPath)
            }
            ctx.setStrokeColor(selectionColor); ctx.setLineWidth(2); ctx.strokePath()
        }

        if let sewingCurrent {
            ctx.addRect(rect(sewingCurrent).insetBy(dx: 1, dy: 1))
            ctx.setStrokeColor(sewingCurrentColor); ctx.setLineWidth(max(1, min(2, size * 0.055))); ctx.strokePath()
        }
    }
}

private struct PatternTiledCanvas: UIViewRepresentable {
    var snapshot: PatternRenderSnapshot

    func makeUIView(context: Context) -> PatternTiledView {
        PatternTiledView()
    }

    func updateUIView(_ uiView: PatternTiledView, context: Context) {
        uiView.update(snapshot)
    }
}

private final class PatternTiledView: UIView {
    override class var layerClass: AnyClass { PatternTiledLayer.self }

    private var tiledLayer: PatternTiledLayer { layer as! PatternTiledLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        isUserInteractionEnabled = false
        tiledLayer.tileSize = CGSize(width: 1024, height: 1024)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(_ snapshot: PatternRenderSnapshot) {
        tiledLayer.setSnapshot(snapshot)
        tiledLayer.setNeedsDisplay()
    }
}

/// Flisene tegnes på bakgrunnstråder av Core Animation, og bare flisene som er
/// synlige. Panorering flytter ferdige fliser og tegner ingenting på nytt.
private final class PatternTiledLayer: CATiledLayer, @unchecked Sendable {
    private let lock = NSLock()
    private var snapshot: PatternRenderSnapshot?

    // Uten dette tones nye fliser inn over 0,25 s, som ser ut som blinking ved hver redigering.
    override class func fadeDuration() -> CFTimeInterval { 0 }

    func setSnapshot(_ snapshot: PatternRenderSnapshot) {
        lock.withLock { self.snapshot = snapshot }
    }

    override func draw(in ctx: CGContext) {
        guard let snapshot = lock.withLock({ snapshot }) else { return }
        snapshot.draw(in: ctx, clip: ctx.boundingBoxOfClipPath)
    }
}

private struct SewingAutoScrollView: UIViewRepresentable {
    var coordinate: GridCoordinate?
    var cellSize: CGFloat
    var contentPadding: CGFloat

    func makeUIView(context: Context) -> UIView {
        UIView(frame: .zero)
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        guard let coordinate else { return }
        scroll(to: coordinate, from: uiView, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            scroll(to: coordinate, from: uiView, animated: true)
        }
    }

    private func scroll(to coordinate: GridCoordinate, from view: UIView, animated: Bool) {
        guard let scrollView = view.enclosingScrollView else { return }

        let targetCenter = CGPoint(
            x: contentPadding + CGFloat(coordinate.x) * cellSize + cellSize / 2,
            y: contentPadding + CGFloat(coordinate.y) * cellSize + cellSize / 2
        )
        let desiredOffset = CGPoint(
            x: targetCenter.x - scrollView.bounds.width / 2,
            y: targetCenter.y - scrollView.bounds.height / 2
        )

        let inset = scrollView.adjustedContentInset
        let minOffset = CGPoint(x: -inset.left, y: -inset.top)
        let maxOffset = CGPoint(
            x: max(minOffset.x, scrollView.contentSize.width - scrollView.bounds.width + inset.right),
            y: max(minOffset.y, scrollView.contentSize.height - scrollView.bounds.height + inset.bottom)
        )
        let clampedOffset = CGPoint(
            x: min(max(desiredOffset.x, minOffset.x), maxOffset.x),
            y: min(max(desiredOffset.y, minOffset.y), maxOffset.y)
        )

        scrollView.setContentOffset(clampedOffset, animated: animated)
    }
}

private extension UIView {
    var enclosingScrollView: UIScrollView? {
        var current = superview
        while let view = current {
            if let scrollView = view as? UIScrollView {
                return scrollView
            }
            current = view.superview
        }
        return nil
    }
}

private struct CellSymbolTemplates {
    var beadPath: Path
    var beadHighlightPath: Path
    var crossStitchPath: Path
    var satinStitchPath: Path

    init(cellSize: CGFloat) {
        let cellRect = CGRect(origin: .zero, size: CGSize(width: cellSize, height: cellSize))
        let beadRect = cellRect.insetBy(dx: cellSize * 0.07, dy: cellSize * 0.07)
        let crossStitchRect = cellRect.insetBy(dx: cellSize * 0.14, dy: cellSize * 0.14)

        beadPath = PatternCellSymbol.beadPath(in: beadRect)
        beadHighlightPath = PatternCellSymbol.beadHighlightPath(in: beadRect)

        var stitch = Path()
        stitch.move(to: CGPoint(x: crossStitchRect.minX, y: crossStitchRect.minY))
        stitch.addLine(to: CGPoint(x: crossStitchRect.maxX, y: crossStitchRect.maxY))
        stitch.move(to: CGPoint(x: crossStitchRect.maxX, y: crossStitchRect.minY))
        stitch.addLine(to: CGPoint(x: crossStitchRect.minX, y: crossStitchRect.maxY))
        crossStitchPath = stitch

        satinStitchPath = Path(cellRect)
    }
}

enum PatternCellSymbol {
    static func beadPath(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(rect.width, rect.height) / 2
        let center = CGPoint(x: rect.midX, y: rect.midY)

        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(245),
            endAngle: .degrees(385),
            clockwise: false
        )
        path.addLine(to: point(center: center, radius: radius, degrees: 65))
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(65),
            endAngle: .degrees(205),
            clockwise: false
        )
        path.closeSubpath()

        return path
    }

    static func beadHighlightPath(in rect: CGRect) -> Path {
        var path = Path()
        let point = rectPoint(in: rect)

        path.move(to: point(0.28, 0.08))
        path.addCurve(to: point(0.89, 0.67), control1: point(0.56, 0.03), control2: point(0.96, 0.30))

        return path
    }

    private static func rectPoint(in rect: CGRect) -> (_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        { x, y in
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
    }

    private static func point(center: CGPoint, radius: CGFloat, degrees: CGFloat) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(
            x: center.x + cos(radians) * radius,
            y: center.y + sin(radians) * radius
        )
    }
}
