import AppKit
import UniformTypeIdentifiers
import CaptureCore

final class AnnotationCanvasView: NSView {
    enum SizePreset: Int, CaseIterable {
        case extraSmall, small, medium, large, extraLarge

        var label: String { ["XS", "S", "M", "L", "XL"][rawValue] }
        var lineThickness: CGFloat { [4, 12, 16, 24, 32][rawValue] }
        var textSize: CGFloat { [32, 40, 52, 64, 82][rawValue] }
    }

    private enum CanvasInteraction {
        case idle
        case panning(lastPoint: CGPoint)
        case creatingAnnotation(start: CGPoint, annotation: Annotation)
        case creatingCrop(start: CGPoint, rect: CGRect)
        case moving(annotation: Annotation, lastPoint: CGPoint, didRecordUndo: Bool)
        case resizing(annotation: Annotation, handle: SelectionHandle, didRecordUndo: Bool)
    }

    private let state: AnnotationDocumentState
    private let toolDefaults: UserDefaults
    private var magnifierCommand = false
    private var drawingMagnifier = false
    func updateMagnifierModifiers(_ flags: NSEvent.ModifierFlags) {
        magnifierCommand = flags.contains(.command)
        needsDisplay = true
    }

    private var zoom: CGFloat = 1
    private(set) var imageOrigin: CGPoint = .zero
    private var hasPanned = false
    private(set) var isSpacePanEnabled = false
    private var interaction: CanvasInteraction = .idle
    private(set) var currentColor: NSColor = CapturePalette.softRed
    private var defaultSize: SizePreset = .medium
    var repositoryStyle = RepositoryStyle() {
        didSet {
            colorOverrides.removeAll()
            sizeOverrides.removeAll()
            backgroundOverridden = false
        }
    }
    private var colorOverrides = Set<Tool>()
    private var sizeOverrides = Set<Tool>()
    private var backgroundOverridden = false
    private var drawingColor: NSColor {
        colorOverrides.contains(state.selectedTool) ? currentColor : repositoryStyle[state.selectedTool].color ?? currentColor
    }
    private var repositorySize: CGFloat? {
        sizeOverrides.contains(state.selectedTool) ? nil : repositoryStyle[state.selectedTool].size
    }
    private var drawingBackground: NSColor {
        backgroundOverridden ? currentTextBackground : repositoryStyle[.text].background ?? currentTextBackground
    }
    private var currentTextBackground = NSColor.black.withAlphaComponent(0.5)
    private var activeTextEditor: TextAnnotationEditorView?
    private weak var activeTextAnnotation: TextAnnotation?
    // Keep the placement across focus changes, such as using text style controls.
    private var textPlacementID: UUID?
    private var activeTextWasNew = false
    private var activeTextDidRecordUndo = false
    var isEditingText: Bool { activeTextEditor != nil }
    var focusedTextEditor: TextAnnotationEditorView? {
        guard let editor = activeTextEditor, window?.firstResponder === editor.textView else { return nil }
        return editor
    }
    var textEditingDidChange: (() -> Void)?
    var isAgentBusy: Bool {
        if isEditingText { return true }
        if case .idle = interaction { return false }
        return true
    }
    var statusHandler: ((String) -> Void)?
    var toolSelectionHandler: ((Tool) -> Void)?
    var droppedFileHandler: ((URL) -> Bool)?
    var droppedImageHandler: ((NSImage) -> Bool)?

    init(toolDefaults: UserDefaults = .standard, state: AnnotationDocumentState) {
        self.state = state
        self.toolDefaults = toolDefaults
        if let raw = toolDefaults.object(forKey: "Capture.toolSize") as? Int,
           let preset = SizePreset(rawValue: raw) { defaultSize = preset }
        currentColor = Self.restoredColor(toolDefaults, key: "Capture.toolColor") ?? currentColor
        currentTextBackground = Self.restoredColor(toolDefaults, key: "Capture.textBackground") ?? currentTextBackground
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedRed: 0.965, green: 0.96, blue: 0.945, alpha: 1).cgColor
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    var zoomPercentage: Int { Int((zoom * 100).rounded()) }

    func toolDidChange() {
        setSpacePanEnabled(false)
        commitActiveTextEdit()
        if state.selectedTool != .select { state.selectedAnnotationID = nil }
        textPlacementID = nil
        cancelInteraction()
        window?.invalidateCursorRects(for: self)
        toolSelectionHandler?(state.selectedTool)
        needsDisplay = true
    }

    func cancelInteraction() {
        interaction = .idle
        window?.invalidateCursorRects(for: self)
        repositionActiveTextEditor()
        needsDisplay = true
    }

    func zoomToFit() {
        hasPanned = false
        guard state.imageSize.width > 0, state.imageSize.height > 0 else { return }
        let inset: CGFloat = 72
        let available = bounds.insetBy(dx: inset, dy: inset).size
        let canvasBounds = state.canvasBounds
        zoom = max(0.05, min(available.width / canvasBounds.width, available.height / canvasBounds.height, 1))
        centerImage()
        repositionActiveTextEditor()
        needsDisplay = true
        statusHandler?("Zoom: fit (\(zoomPercentage)%)")
    }

    func commitTextEditing() {
        commitActiveTextEdit()
    }

    func zoomIn() {
        zoomBy(1.25)
    }

    func zoomOut() {
        zoomBy(0.8)
    }

    func resetZoom() {
        guard state.hasImage else { return }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let viewport = ViewportTransform(zoom: zoom, imageOrigin: imageOrigin).zoomed(to: 1, aroundViewPoint: center)
        zoom = viewport.zoom
        imageOrigin = viewport.imageOrigin
        repositionActiveTextEditor()
        needsDisplay = true
        statusHandler?("Zoom: 100%")
    }

    private func zoomBy(_ factor: CGFloat) {
        guard state.hasImage else { return }
        let nextZoom = min(8, max(0.05, zoom * factor))
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let viewport = ViewportTransform(zoom: zoom, imageOrigin: imageOrigin).zoomed(to: nextZoom, aroundViewPoint: center)
        zoom = viewport.zoom
        imageOrigin = viewport.imageOrigin
        repositionActiveTextEditor()
        needsDisplay = true
        statusHandler?("Zoom: \(zoomPercentage)%")
    }

    override func layout() {
        super.layout()
        if state.hasImage, zoom <= 1, !hasPanned {
            centerImage()
        }
        repositionActiveTextEditor()
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        let cursor: NSCursor
        switch state.selectedTool {
        case .select:
            if case .panning = interaction { cursor = .closedHand }
            else { cursor = isSpacePanEnabled ? .openHand : .arrow }
        case .text:
            cursor = .iBeam
        case .step, .arrow, .blur, .crop, .rectangle, .ellipse, .highlighter:
            cursor = .crosshair
        }
        addCursorRect(bounds, cursor: cursor)
    }

    func setSpacePanEnabled(_ enabled: Bool) {
        isSpacePanEnabled = enabled && state.hasImage && state.selectedTool == .select && !isEditingText
        if !isSpacePanEnabled, case .panning = interaction { interaction = .idle }
        window?.invalidateCursorRects(for: self)
    }

    private func pan(by delta: CGPoint) {
        guard delta.x != 0 || delta.y != 0 else { return }
        imageOrigin.x += delta.x
        imageOrigin.y += delta.y
        hasPanned = true
        repositionActiveTextEditor()
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        guard state.hasImage else { super.scrollWheel(with: event); return }
        guard case .idle = interaction else { return }
        // AppKit supplies signed deltas honoring the user's scrolling direction.
        let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
        pan(by: CGPoint(x: event.scrollingDeltaX * multiplier, y: event.scrollingDeltaY * multiplier))
    }

    override func draw(_ dirtyRect: NSRect) {
        drawCanvasContent(dirtyRect)
        if let context = NSGraphicsContext.current?.cgContext { drawResizeMagnifier(in: context) }
    }

    private func drawCanvasContent(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        NSColor(calibratedRed: 0.965, green: 0.96, blue: 0.945, alpha: 1).setFill()
        dirtyRect.fill()

        guard let baseCGImage = state.baseCGImage else {
            drawPlaceholder(in: dirtyRect)
            return
        }

        context.saveGState()
        context.translateBy(x: imageOrigin.x, y: imageOrigin.y)
        context.scaleBy(x: zoom, y: zoom)
        let imageRect = CGRect(origin: .zero, size: state.imageSize)
        var previewBounds = state.canvasBounds
        if case let .creatingAnnotation(_, annotation) = interaction, !(annotation is BlurAnnotation) {
            previewBounds = previewBounds.union(annotation.renderedBounds).integral
        }
        context.saveGState()
        context.addRect(previewBounds)
        context.addRect(imageRect)
        context.clip(using: .evenOdd)
        context.setFillColor(NSColor.white.cgColor)
        context.fill(previewBounds)
        context.restoreGState()
        context.draw(baseCGImage, in: imageRect)

        let activeAnnotation: Annotation?
        if case let .creatingAnnotation(_, annotation) = interaction {
            activeAnnotation = annotation
        } else {
            activeAnnotation = nil
        }

        for annotation in state.annotations where annotation is BlurAnnotation {
            annotation.draw(in: context, baseImage: baseCGImage, imageSize: state.imageSize, scale: zoom)
        }

        if let activeAnnotation, activeAnnotation is BlurAnnotation {
            activeAnnotation.draw(in: context, baseImage: baseCGImage, imageSize: state.imageSize, scale: zoom)
        }

        for annotation in state.annotations where !(annotation is BlurAnnotation) {
            if annotation.id == activeTextAnnotation?.id, let text = annotation as? TextAnnotation {
                text.drawBackground(in: context)
            } else {
                annotation.draw(in: context, baseImage: baseCGImage, imageSize: state.imageSize, scale: zoom)
            }
        }

        if let activeAnnotation, !(activeAnnotation is BlurAnnotation) {
            activeAnnotation.draw(in: context, baseImage: baseCGImage, imageSize: state.imageSize, scale: zoom)
        }

        if !drawingMagnifier, let selected = state.annotation(with: state.selectedAnnotationID) {
            drawSelection(for: selected, in: context)
        }

        if let activeAnnotation {
            drawSelection(for: activeAnnotation, in: context)
        }

        let visibleCrop: CGRect?
        if case let .creatingCrop(_, rect) = interaction {
            visibleCrop = rect
        } else {
            visibleCrop = state.cropRect
        }
        if let crop = visibleCrop {
            drawCrop(crop, in: context)
        }
        context.restoreGState()
    }

    private func drawResizeMagnifier(in context: CGContext) {
        guard !drawingMagnifier, magnifierCommand, window?.isKeyWindow == true,
              case let .resizing(annotation, handle, _) = interaction,
              let center = AnnotationSelectionGeometry.handleCenters(for: annotation).first(where: { $0.0 == handle })?.1 else { return }
        let point = CGPoint(x: imageOrigin.x + center.x * zoom, y: imageOrigin.y + center.y * zoom)
        let size: CGFloat = 160
        var x = point.x + 28
        var y = point.y + 28
        if x + size > bounds.maxX { x = point.x - size - 28 }
        if y + size > bounds.maxY { y = point.y - size - 28 }
        let rect = CGRect(x: max(bounds.minX + 8, min(x, bounds.maxX - size - 8)),
                          y: max(bounds.minY + 8, min(y, bounds.maxY - size - 8)), width: size, height: size)
        let stored = toolDefaults.integer(forKey: "Capture.resizeMagnification")
        let factor = CGFloat([4, 6, 8, 12, 16].contains(stored) ? stored : 4)
        context.saveGState()
        context.addEllipse(in: rect)
        context.clip()
        context.translateBy(x: rect.midX, y: rect.midY)
        context.scaleBy(x: factor, y: factor)
        context.translateBy(x: -point.x, y: -point.y)
        drawingMagnifier = true
        drawCanvasContent(bounds)
        drawingMagnifier = false
        context.restoreGState()
        context.saveGState()
        context.setStrokeColor(NSColor.labelColor.cgColor)
        context.setLineWidth(2)
        context.strokeEllipse(in: rect)
        for (color, width) in [(NSColor.white, CGFloat(3)), (NSColor.black, CGFloat(1))] {
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(width)
            context.move(to: CGPoint(x: rect.midX - 8, y: rect.midY))
            context.addLine(to: CGPoint(x: rect.midX + 8, y: rect.midY))
            context.move(to: CGPoint(x: rect.midX, y: rect.midY - 8))
            context.addLine(to: CGPoint(x: rect.midX, y: rect.midY + 8))
            context.strokePath()
        }
        context.restoreGState()
    }

    private func drawPlaceholder(in rect: CGRect) {
        let cardWidth = min(bounds.width - 96, 680)
        let cardHeight: CGFloat = 220
        let card = CGRect(x: bounds.midX - cardWidth / 2, y: bounds.midY - cardHeight / 2, width: cardWidth, height: cardHeight)

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.08)
        shadow.shadowBlurRadius = 18
        shadow.shadowOffset = NSSize(width: 0, height: -4)

        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        let cardPath = NSBezierPath(roundedRect: card, xRadius: 24, yRadius: 24)
        NSColor.white.withAlphaComponent(0.88).setFill()
        cardPath.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSColor(calibratedRed: 0.82, green: 0.80, blue: 0.74, alpha: 1).setStroke()
        cardPath.lineWidth = 1
        cardPath.stroke()

        let title = "Drop, paste, or open an image"
        let subtitle = "Arrows, text, blur, crop, shapes, copy, export."
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 30, weight: .semibold),
            .foregroundColor: NSColor(calibratedWhite: 0.12, alpha: 1),
            .paragraphStyle: paragraph
        ]
        let subtitleAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .regular),
            .foregroundColor: NSColor(calibratedWhite: 0.38, alpha: 1),
            .paragraphStyle: paragraph
        ]
        title.draw(in: CGRect(x: card.minX + 24, y: card.midY + 8, width: card.width - 48, height: 40), withAttributes: titleAttributes)
        subtitle.draw(in: CGRect(x: card.minX + 24, y: card.midY - 28, width: card.width - 48, height: 24), withAttributes: subtitleAttributes)
    }

    private func drawSelection(_ rect: CGRect, in context: CGContext) {
        guard rect.width > 0 || rect.height > 0 else { return }
        context.saveGState()
        context.setStrokeColor(NSColor.selectedControlColor.cgColor)
        context.setLineWidth(2 / max(zoom, 0.01))
        context.setLineDash(phase: 0, lengths: [6 / max(zoom, 0.01), 4 / max(zoom, 0.01)])
        context.stroke(rect.normalized.insetBy(dx: -6 / max(zoom, 0.01), dy: -6 / max(zoom, 0.01)))
        context.restoreGState()
    }

    private func drawSelection(for annotation: Annotation, in context: CGContext) {
        guard !(annotation is HighlightAnnotation) else { return }
        if annotation is ArrowAnnotation {
            drawArrowSelection(annotation, in: context)
            return
        }

        drawSelection(annotation.bounds, in: context)
        for (_, center) in AnnotationSelectionGeometry.handleCenters(for: annotation) {
            drawHandle(center, in: context)
        }
    }

    private func drawArrowSelection(_ annotation: Annotation, in context: CGContext) {
        guard let arrow = annotation as? ArrowAnnotation else { return }
        context.saveGState()
        context.setStrokeColor(NSColor.selectedControlColor.cgColor)
        context.setLineWidth(2 / max(zoom, 0.01))
        context.setLineDash(phase: 0, lengths: [6 / max(zoom, 0.01), 4 / max(zoom, 0.01)])
        context.move(to: arrow.start)
        context.addLine(to: arrow.end)
        context.strokePath()
        context.restoreGState()
        drawHandle(arrow.start, in: context)
        drawHandle(arrow.end, in: context)
    }

    private func drawHandle(_ center: CGPoint, in context: CGContext) {
        let size = 10 / max(zoom, 0.01)
        let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
        context.saveGState()
        context.setFillColor(NSColor.white.cgColor)
        context.setStrokeColor(NSColor.selectedControlColor.cgColor)
        context.setLineWidth(2 / max(zoom, 0.01))
        context.fillEllipse(in: rect)
        context.strokeEllipse(in: rect)
        context.restoreGState()
    }

    private func drawCrop(_ rect: CGRect, in context: CGContext) {
        let crop = rect.normalized
        context.saveGState()
        context.setStrokeColor(NSColor.systemYellow.cgColor)
        context.setLineWidth(3 / max(zoom, 0.01))
        context.setLineDash(phase: 0, lengths: [10 / max(zoom, 0.01), 5 / max(zoom, 0.01)])
        context.stroke(crop)
        context.restoreGState()
    }

    override func mouseDown(with event: NSEvent) {
        updateMagnifierModifiers(event.modifierFlags)
        if isSpacePanEnabled, state.selectedTool == .select, state.hasImage {
            window?.makeFirstResponder(self)
            interaction = .panning(lastPoint: convert(event.locationInWindow, from: nil))
            window?.invalidateCursorRects(for: self)
            return
        }
        if state.selectedTool == .text,
           let text = state.annotation(with: textPlacementID) as? TextAnnotation,
           !text.bounds.contains(imagePoint(for: event.locationInWindow)) {
            state.selectedTool = .select
            toolDidChange()
            statusHandler?("Tool: select")
        }
        window?.makeFirstResponder(self)
        commitActiveTextEdit()
        guard state.hasImage else { return }
        let rawPoint = imagePoint(for: event.locationInWindow)
        interaction = .idle

        if state.selectedTool != .step, state.selectedTool != .highlighter,
           let selected = state.annotation(with: state.selectedAnnotationID),
           let handle = AnnotationSelectionGeometry.hitHandle(at: rawPoint, annotation: selected, hitRadius: 10 / max(zoom, 0.01)) {
            interaction = .resizing(annotation: selected, handle: handle, didRecordUndo: false)
            needsDisplay = true
            return
        }

        if state.selectedTool == .select {
            let hit = state.annotation(at: rawPoint)
            state.selectedAnnotationID = hit?.id
            if event.clickCount >= 2, let text = hit as? TextAnnotation {
                beginEditing(text)
                needsDisplay = true
                return
            }
            if let hit {
                interaction = .moving(annotation: hit, lastPoint: rawPoint, didRecordUndo: false)
            }
            needsDisplay = true
            return
        }

        let point = rawPoint.clamped(to: state.selectedTool == .crop ? state.canvasBounds : CGRect(origin: .zero, size: state.imageSize))
        switch state.selectedTool {
        case .step:
            guard let number = state.nextStepNumber else { statusHandler?("All step numbers are in use"); return }
            state.addAnnotation(StepAnnotation(center: rawPoint, number: number, diameter: repositorySize ?? drawingSize.textSize, color: drawingColor), select: false)
            statusHandler?("Added step \(number)")
        case .highlighter:
            interaction = .creatingAnnotation(start: rawPoint, annotation: HighlightAnnotation(points: [rawPoint], color: drawingColor, strokeWidth: repositorySize ?? drawingSize.lineThickness * 3))
        case .arrow:
            interaction = .creatingAnnotation(start: rawPoint, annotation: ArrowAnnotation(start: rawPoint, end: rawPoint, color: drawingColor, strokeWidth: repositorySize ?? drawingSize.lineThickness))
        case .text:
            let annotation = TextAnnotation(
                bounds: CGRect(origin: rawPoint, size: .zero),
                text: "",
                fontSize: repositorySize ?? drawingSize.textSize,
                textColor: drawingColor,
                backgroundColor: drawingBackground,
                drawsBackground: drawingBackground.alphaComponent > 0
            )
            interaction = .creatingAnnotation(start: rawPoint, annotation: annotation)
        case .blur:
            interaction = .creatingAnnotation(start: point, annotation: BlurAnnotation(bounds: CGRect(origin: point, size: .zero)))
        case .rectangle:
            interaction = .creatingAnnotation(start: rawPoint, annotation: RectangleAnnotation(bounds: CGRect(origin: rawPoint, size: .zero), strokeColor: drawingColor, strokeWidth: repositorySize ?? drawingSize.lineThickness))
        case .ellipse:
            interaction = .creatingAnnotation(start: rawPoint, annotation: EllipseAnnotation(bounds: CGRect(origin: rawPoint, size: .zero), strokeColor: drawingColor, strokeWidth: repositorySize ?? drawingSize.lineThickness))
        case .crop:
            interaction = .creatingCrop(start: point, rect: CGRect(origin: point, size: .zero))
        case .select:
            break
        }
        needsDisplay = true
    }

    private func beginEditing(_ annotation: TextAnnotation, isNew: Bool = false) {
        activeTextEditor?.removeFromSuperview()
        let editor = TextAnnotationEditorView(
            frame: viewRect(forImageRect: annotation.bounds),
            text: annotation.text,
            font: textEditorFont(for: annotation),
            textColor: annotation.textColor,
            maximumSize: CGSize(width: annotation.bounds.width * zoom, height: .greatestFiniteMagnitude),
            scale: zoom
        )
        editor.resizeHandleHitTest = { [weak self] point in
            guard let self, let selected = self.state.annotation(with: self.state.selectedAnnotationID) else { return false }
            let imagePoint = self.imagePoint(for: self.convert(point, to: nil))
            return AnnotationSelectionGeometry.hitHandle(at: imagePoint, annotation: selected, hitRadius: 10 / max(self.zoom, 0.01)) != nil
        }
        editor.onTextChanged = { [weak self] _, size in
            self?.resizeActiveTextAnnotation(toViewSize: size)
        }
        editor.onEditingEnded = { [weak self] _, _ in
            self?.commitActiveTextEdit()
        }
        addSubview(editor)
        activeTextEditor = editor
        activeTextAnnotation = annotation
        activeTextWasNew = isNew
        activeTextDidRecordUndo = false
        editor.focusAtEnd()
        textEditingDidChange?()
    }

    private func commitActiveTextEdit() {
        guard let editor = activeTextEditor else { return }
        editor.onTextChanged = nil
        editor.onEditingEnded = nil

        updateActiveText()
        editor.removeFromSuperview()
        activeTextEditor = nil
        activeTextAnnotation = nil
        activeTextWasNew = false
        activeTextDidRecordUndo = false
        textEditingDidChange?()
        needsDisplay = true
    }

    private func updateActiveText() {
        guard let editor = activeTextEditor, let annotation = activeTextAnnotation,
              editor.text != annotation.text else { return }
        recordActiveTextUndoIfNeeded()
        annotation.text = editor.text
    }

    private func repositionActiveTextEditor() {
        guard let editor = activeTextEditor, let annotation = activeTextAnnotation else { return }
        editor.updateFrame(
            viewRect(forImageRect: annotation.bounds),
            font: textEditorFont(for: annotation),
            textColor: annotation.textColor,
            maximumSize: CGSize(width: annotation.bounds.width * zoom, height: .greatestFiniteMagnitude),
            scale: zoom
        )
    }

    private func resizeActiveTextAnnotation(toViewSize viewSize: CGSize) {
        guard let annotation = activeTextAnnotation else { return }
        let newSize = imageSize(forViewSize: viewSize)
        let updatedBounds = CGRect(origin: annotation.bounds.origin, size: newSize)
        if updatedBounds != annotation.bounds {
            recordActiveTextUndoIfNeeded()
            annotation.bounds = updatedBounds
        }
        activeTextEditor?.setFrameOrigin(viewRect(forImageRect: annotation.bounds).origin)
        if activeTextEditor?.hasOverflow == true {
            statusHandler?("Text exceeds box height; resize the box to show all text")
        }
        needsDisplay = true
    }

    private func textEditorFont(for annotation: TextAnnotation) -> NSFont {
        .boldSystemFont(ofSize: max(1, annotation.fontSize * zoom))
    }

    private func imageSize(forViewSize viewSize: CGSize) -> CGSize {
        CGSize(width: viewSize.width / zoom, height: ceil(viewSize.height / zoom))
    }

    private func recordActiveTextUndoIfNeeded() {
        guard !activeTextWasNew, !activeTextDidRecordUndo else { return }
        state.recordUndoSnapshot()
        activeTextDidRecordUndo = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard state.hasImage else { return }
        let rawPoint = imagePoint(for: event.locationInWindow)
        let point = rawPoint.clamped(to: state.selectedTool == .crop ? state.canvasBounds : CGRect(origin: .zero, size: state.imageSize))

        switch interaction {
        case .idle:
            return
        case let .panning(lastPoint):
            let point = convert(event.locationInWindow, from: nil)
            pan(by: CGPoint(x: point.x - lastPoint.x, y: point.y - lastPoint.y))
            interaction = .panning(lastPoint: point)
        case let .resizing(annotation, handle, didRecordUndo):
            if !didRecordUndo {
                state.recordUndoSnapshot()
                interaction = .resizing(annotation: annotation, handle: handle, didRecordUndo: true)
            }
            let resizePoint = state.selectedTool == .select || annotation is TextAnnotation ? rawPoint : point
            if AnnotationSelectionGeometry.applyResize(annotation: annotation, handle: handle, to: resizePoint), annotation is TextAnnotation {
                repositionActiveTextEditor()
            }
        case let .moving(annotation, lastPoint, didRecordUndo):
            if !didRecordUndo {
                state.recordUndoSnapshot()
                interaction = .moving(annotation: annotation, lastPoint: lastPoint, didRecordUndo: true)
            }
            annotation.moveBy(dx: rawPoint.x - lastPoint.x, dy: rawPoint.y - lastPoint.y)
            interaction = .moving(annotation: annotation, lastPoint: rawPoint, didRecordUndo: true)
        case let .creatingAnnotation(start, annotation):
            let end = annotation is BlurAnnotation ? point : rawPoint
            let rect = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y).normalized
            if let highlight = annotation as? HighlightAnnotation {
                if highlight.points.last != end { highlight.points.append(end) }
            } else if let arrow = annotation as? ArrowAnnotation {
                arrow.end = end
            } else {
                annotation.bounds = rect
            }
        case let .creatingCrop(start, _):
            let rect = CGRect(x: start.x, y: start.y, width: point.x - start.x, height: point.y - start.y).normalized
            interaction = .creatingCrop(start: start, rect: rect)
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            interaction = .idle
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }

        if case let .panning(lastPoint) = interaction {
            let point = convert(event.locationInWindow, from: nil)
            pan(by: CGPoint(x: point.x - lastPoint.x, y: point.y - lastPoint.y))
            return
        }

        if case let .creatingAnnotation(start, annotation) = interaction, let text = annotation as? TextAnnotation {
            let end = imagePoint(for: event.locationInWindow)
            text.bounds = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y).normalized
            guard text.bounds.width * zoom > 4, text.bounds.height * zoom > 4 else { return }
            state.addAnnotation(text, select: true)
            beginEditing(text, isNew: true)
            textPlacementID = text.id
            statusHandler?("Added text annotation")
            return
        }

        // Include the final pointer position even if no drag event arrived there.
        if case let .creatingAnnotation(start, annotation) = interaction, !(annotation is BlurAnnotation) {
            let end = imagePoint(for: event.locationInWindow)
            if let highlight = annotation as? HighlightAnnotation {
                if highlight.points.last != end { highlight.points.append(end) }
            } else if let arrow = annotation as? ArrowAnnotation {
                arrow.end = end
            } else {
                annotation.bounds = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y).normalized
            }
        }

        if case let .creatingAnnotation(_, annotation) = interaction,
           annotation is HighlightAnnotation || annotation.bounds.width > 4 || annotation.bounds.height > 4 {
            if annotation is BlurAnnotation {
                state.applyBlur(annotation.bounds)
                statusHandler?("Blur applied. Use File → Make Blurs into Permanent Redactions before closing.")
                return
            }
            state.addAnnotation(annotation, select: true)
            statusHandler?("Added \(state.selectedTool.rawValue) annotation")
            return
        }

        if case let .creatingCrop(_, crop) = interaction, crop.width > 4, crop.height > 4 {
            state.applyCrop(crop)
            centerImage()
            statusHandler?("Cropped image")
        }
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        if let urlString = pasteboard.string(forType: .fileURL), let url = URL(string: urlString) {
            return droppedFileHandler?(url) ?? false
        }
        if let image = NSImage(pasteboard: pasteboard) {
            return droppedImageHandler?(image) ?? false
        }
        return false
    }

    private func centerImage() {
        guard state.imageSize.width > 0, state.imageSize.height > 0 else { return }
        imageOrigin = CGPoint(
            x: bounds.midX - state.canvasBounds.midX * zoom,
            y: bounds.midY - state.canvasBounds.midY * zoom
        )
    }

    private func imagePoint(for windowPoint: CGPoint) -> CGPoint {
        let local = convert(windowPoint, from: nil)
        return ViewportTransform(zoom: zoom, imageOrigin: imageOrigin).imagePoint(forViewPoint: local)
    }

    func viewPoint(forImagePoint point: CGPoint) -> CGPoint {
        ViewportTransform(zoom: zoom, imageOrigin: imageOrigin).viewPoint(forImagePoint: point)
    }

    private func viewRect(forImageRect imageRect: CGRect) -> CGRect {
        let normalized = imageRect.normalized
        let origin = viewPoint(forImagePoint: normalized.origin)
        return CGRect(x: origin.x, y: origin.y, width: normalized.width * zoom, height: normalized.height * zoom)
    }

    // Store portable components rather than archiving AppKit colour objects.
    private static func restoredColor(_ defaults: UserDefaults, key: String) -> NSColor? {
        guard let components = defaults.array(forKey: key) as? [Double], components.count == 4,
              components.allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { return nil }
        return NSColor(srgbRed: components[0], green: components[1], blue: components[2], alpha: components[3])
    }

    private func saveColor(_ color: NSColor, key: String) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return }
        toolDefaults.set([Double(rgb.redComponent), Double(rgb.greenComponent),
                          Double(rgb.blueComponent), Double(rgb.alphaComponent)], forKey: key)
    }

    var selectedTextBackground: NSColor {
        guard let text = state.annotation(with: state.selectedAnnotationID) as? TextAnnotation else {
            return drawingBackground
        }
        return text.backgroundColor.withAlphaComponent(text.drawsBackground ? text.backgroundColor.alphaComponent : 0)
    }

    func applySelectedTextBackground(_ color: NSColor) {
        commitActiveTextEdit()
        backgroundOverridden = true
        currentTextBackground = color
        saveColor(color, key: "Capture.textBackground")
        if state.applyTextBackgroundToSelected(color) {
            statusHandler?("Changed text background")
            needsDisplay = true
        } else {
            statusHandler?("Text background selected")
        }
    }

    func applySelectedColor(_ color: NSColor) {
        colorOverrides.insert(state.selectedTool)
        currentColor = color
        saveColor(color, key: "Capture.toolColor")
        if state.applyColorToSelected(color) {
            statusHandler?("Changed color")
            needsDisplay = true
        } else {
            statusHandler?("Color selected")
        }
    }

    var selectedColor: NSColor {
        switch state.annotation(with: state.selectedAnnotationID) {
        case let step as StepAnnotation: return step.color
        case let text as TextAnnotation: return text.textColor
        case let arrow as ArrowAnnotation: return arrow.color
        case let highlight as HighlightAnnotation: return highlight.color
        case let rectangle as RectangleAnnotation: return rectangle.strokeColor
        case let ellipse as EllipseAnnotation: return ellipse.strokeColor
        default: return drawingColor
        }
    }

    var selectedSizePreset: SizePreset? {
        let thickness: CGFloat
        switch state.annotation(with: state.selectedAnnotationID) {
        case let step as StepAnnotation: return SizePreset.allCases.first { $0.textSize == step.diameter }
        case let highlight as HighlightAnnotation: thickness = highlight.strokeWidth / 3
        case let text as TextAnnotation:
            return SizePreset.allCases.first { $0.textSize == text.fontSize }
        case let arrow as ArrowAnnotation: thickness = arrow.strokeWidth
        case let rectangle as RectangleAnnotation: thickness = rectangle.strokeWidth
        case let ellipse as EllipseAnnotation: thickness = ellipse.strokeWidth
        case .none:
            guard let size = repositorySize else { return defaultSize }
            if state.selectedTool == .text || state.selectedTool == .step {
                return SizePreset.allCases.first { $0.textSize == size }
            }
            thickness = state.selectedTool == .highlighter ? size / 3 : size
        default: return nil
        }
        return SizePreset.allCases.first { $0.lineThickness == thickness }
    }

    var canChangeSize: Bool {
        state.selectedTool != .blur && state.selectedTool != .crop
            && !(state.annotation(with: state.selectedAnnotationID) is BlurAnnotation)
    }

    // A retained selection and the next annotation use the same displayed preset.
    private var drawingSize: SizePreset { selectedSizePreset ?? defaultSize }

    func applySelectedSize(_ preset: SizePreset) {
        updateActiveText()
        sizeOverrides.insert(state.selectedTool)
        defaultSize = preset
        toolDefaults.set(preset.rawValue, forKey: "Capture.toolSize")
        let selectedIsText = state.annotation(with: state.selectedAnnotationID) is TextAnnotation
        let selectedIsHighlight = state.annotation(with: state.selectedAnnotationID) is HighlightAnnotation
        let selectedIsStep = state.annotation(with: state.selectedAnnotationID) is StepAnnotation
        let size = selectedIsText || selectedIsStep ? preset.textSize : preset.lineThickness * (selectedIsHighlight ? 3 : 1)
        if state.applyThicknessToSelected(size) {
            repositionActiveTextEditor()
            if selectedIsText {
                statusHandler?("Changed font size")
            } else {
                statusHandler?("Changed thickness")
            }
            needsDisplay = true
        } else {
            statusHandler?("Size selected")
        }
    }
}

private extension CGPoint {
    func clamped(to bounds: CGRect) -> CGPoint {
        CGPoint(x: min(max(bounds.minX, x), bounds.maxX), y: min(max(bounds.minY, y), bounds.maxY))
    }
}
