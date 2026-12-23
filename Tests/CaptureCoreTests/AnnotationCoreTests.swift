import AppKit
import XCTest
@testable import CaptureCore

final class AnnotationCoreTests: XCTestCase {
    func testDuplicateAnnotationsPreserveStyleAndSupportUndo() throws {
        let rect = CGRect(x: 20, y: 40, width: 120, height: 60)
        let originals: [Annotation] = [
            ArrowAnnotation(start: rect.origin, end: CGPoint(x: 140, y: 100), color: .blue, strokeWidth: 24),
            TextAnnotation(bounds: rect, text: "Duplicate me", fontSize: 40, textColor: .green, backgroundColor: .purple, drawsBackground: false),
            RectangleAnnotation(bounds: rect, strokeColor: .blue, strokeWidth: 12),
            EllipseAnnotation(bounds: rect, strokeColor: .green, strokeWidth: 32),
            HighlightAnnotation(points: [rect.origin, CGPoint(x: rect.maxX, y: rect.maxY)], color: .yellow, strokeWidth: 32),
            BlurAnnotation(bounds: rect, radius: 22)
        ]
        for original in originals {
            let state = AnnotationDocumentState()
            state.addAnnotation(original)
            let copy = try XCTUnwrap(state.duplicateSelectedAnnotation())
            XCTAssertFalse(copy === original)
            XCTAssertNotEqual(copy.id, original.id)
            XCTAssertEqual(copy.bounds, original.bounds.offsetBy(dx: 20, dy: -20))
            XCTAssertEqual(state.selectedAnnotationID, copy.id)
            XCTAssertEqual(copy.copyAnnotation().id, copy.id, "Snapshots retain identity")
            switch (original, copy) {
            case let (a as ArrowAnnotation, b as ArrowAnnotation):
                XCTAssertEqual(a.color, b.color); XCTAssertEqual(a.strokeWidth, b.strokeWidth)
            case let (a as TextAnnotation, b as TextAnnotation):
                XCTAssertEqual(a.text, b.text); XCTAssertEqual(a.fontSize, b.fontSize)
                XCTAssertEqual(a.textColor, b.textColor); XCTAssertEqual(a.backgroundColor, b.backgroundColor)
                XCTAssertEqual(a.drawsBackground, b.drawsBackground)
            case let (a as RectangleAnnotation, b as RectangleAnnotation):
                XCTAssertEqual(a.strokeColor, b.strokeColor); XCTAssertEqual(a.strokeWidth, b.strokeWidth)
            case let (a as EllipseAnnotation, b as EllipseAnnotation):
                XCTAssertEqual(a.strokeColor, b.strokeColor); XCTAssertEqual(a.strokeWidth, b.strokeWidth)
            case let (a as HighlightAnnotation, b as HighlightAnnotation):
                XCTAssertEqual(a.color, b.color); XCTAssertEqual(a.strokeWidth, b.strokeWidth)
            case let (a as BlurAnnotation, b as BlurAnnotation): XCTAssertEqual(a.radius, b.radius)
            default: XCTFail("Duplicate changed annotation type")
            }
            copy.moveBy(dx: 100, dy: 0)
            XCTAssertEqual(original.bounds, rect)
            XCTAssertTrue(state.undo())
            XCTAssertEqual(state.annotations.count, 1)
            XCTAssertEqual(state.selectedAnnotationID, original.id)
            XCTAssertTrue(state.redo())
            XCTAssertEqual(state.annotations.count, 2)
            XCTAssertEqual(state.selectedAnnotationID, copy.id)
        }
        let empty = AnnotationDocumentState()
        let revision = empty.revisionID
        XCTAssertNil(empty.duplicateSelectedAnnotation())
        XCTAssertEqual(empty.revisionID, revision)
        XCTAssertFalse(empty.undo())
    }

    func testHighlighterRenderingAndEditing() throws {
        let points = [CGPoint(x: 20, y: 50), CGPoint(x: 80, y: 50), CGPoint(x: 20, y: 50)]
        let highlight = HighlightAnnotation(points: points, color: NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1), strokeWidth: 20)
        let standalone = NSBitmapImageRep(cgImage: try XCTUnwrap(ImageRenderer.renderAnnotation(highlight)))
        XCTAssertEqual(try XCTUnwrap(standalone.colorAt(x: standalone.pixelsWide / 2, y: standalone.pixelsHigh / 2)).alphaComponent, 0.35, accuracy: 0.02)
        for background in [NSColor.black, .white] {
            let state = AnnotationDocumentState()
            state.load(image: solidImage(width: 100, height: 100, color: background))
            state.addAnnotation(highlight.copyAnnotation())
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(state.imageData())))
            let pixel = try XCTUnwrap(bitmap.colorAt(x: 50, y: 50)?.usingColorSpace(.sRGB))
            XCTAssertEqual(pixel.alphaComponent, 1, accuracy: 0.01)
            if background == .black {
                var channels = [UInt](repeating: 0, count: 4)
                bitmap.getPixel(&channels, atX: 50, y: 50)
                XCTAssertEqual(Double(channels[0]) / 255, 0.35, accuracy: 0.02)
                XCTAssertEqual(Double(channels[1]) / 255, 0.35, accuracy: 0.02)
            } else {
                XCTAssertEqual(pixel.redComponent, 1, accuracy: 0.01)
                // Sample the encoded sRGB bytes; NSColor conversion can use the display profile.
                var channels = [UInt](repeating: 0, count: 4)
                bitmap.getPixel(&channels, atX: 50, y: 50)
                XCTAssertEqual(Double(channels[2]) / 255, 0.65, accuracy: 0.02)
            }
            XCTAssertTrue(state.applyColorToSelected(.green))
            XCTAssertTrue(state.applyThicknessToSelected(40))
            XCTAssertTrue(state.undo())
            XCTAssertEqual((state.annotations[0] as! HighlightAnnotation).strokeWidth, 20)
        }
        XCTAssertTrue(AnnotationSelectionGeometry.handleCenters(for: highlight).isEmpty)
        XCTAssertTrue(highlight.hitTest(CGPoint(x: 50, y: 55)))
        XCTAssertFalse(highlight.hitTest(CGPoint(x: 50, y: 90)))
        highlight.bounds = CGRect(x: -20, y: -10, width: 120, height: 40)
        XCTAssertEqual(highlight.points[0], CGPoint(x: -20, y: 10))
        XCTAssertEqual(highlight.points[1], CGPoint(x: 100, y: 10))
    }

    func testArrowHitTestingIncludesLineAndExcludesFarPoint() {
        let arrow = ArrowAnnotation(start: CGPoint(x: 10, y: 10), end: CGPoint(x: 110, y: 10), strokeWidth: 6)
        XCTAssertTrue(arrow.hitTest(CGPoint(x: 50, y: 12)))
        XCTAssertFalse(arrow.hitTest(CGPoint(x: 50, y: 60)))
    }

    func testTextLayoutCentersSingleAndMultipleLines() {
        for text in ["Centered", "First line\nSecond line", "Ends with newline\n", ""] {
            let font = NSFont.boldSystemFont(ofSize: 32)
            let storage = NSTextStorage(string: text, attributes: TextAnnotationLayout.attributes(font: font, color: .red))
            let manager = NSLayoutManager()
            let container = NSTextContainer()
            TextAnnotationLayout.configure(container, width: 400)
            manager.addTextContainer(container)
            storage.addLayoutManager(manager)
            let height = TextAnnotationLayout.contentHeight(manager: manager, container: container, font: font)
            let offset = TextAnnotationLayout.verticalOffset(height: 240, contentHeight: height)
            XCTAssertEqual(offset + height / 2, 120, accuracy: 0.001)
            XCTAssertEqual(container.containerSize.width, 380)
            let paragraph = TextAnnotationLayout.attributes(font: font, color: .red)[.paragraphStyle] as! NSParagraphStyle
            XCTAssertEqual(paragraph.alignment, .center)
        }
        XCTAssertEqual(TextAnnotationLayout.verticalOffset(height: 20, contentHeight: 100), 6)
    }

    func testTextAnnotationDefaultsToHalfOpacityBlackBackground() {
        let text = TextAnnotation(bounds: CGRect(x: 10, y: 10, width: 120, height: 48))
        XCTAssertTrue(text.drawsBackground)
        XCTAssertEqual(text.backgroundColor.usingColorSpace(.sRGB), NSColor.black.withAlphaComponent(0.5).usingColorSpace(.sRGB))
        XCTAssertEqual(text.textColor.usingColorSpace(.sRGB), CapturePalette.softRed.usingColorSpace(.sRGB))
    }

    func testTextRenderingStillChangesPixelsWithoutBackground() throws {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 220, height: 120, color: .white))
        state.addAnnotation(TextAnnotation(bounds: CGRect(x: 20, y: 24, width: 180, height: 70), text: "A", fontSize: 54, drawsBackground: false))
        let flattened = try XCTUnwrap(state.flattenedImage())
        XCTAssertGreaterThan(flattened.countNonWhitePixels(), 20)
        let corner = try XCTUnwrap(flattened.sampleColor(x: 22, y: 26))
        XCTAssertEqual(corner.brightnessComponent, 1, accuracy: 0.001)
    }

    func testTextBackgroundChangesAreUndoableAndDoNotChangeForeground() throws {
        let state = AnnotationDocumentState()
        let text = TextAnnotation(bounds: CGRect(x: 10, y: 10, width: 120, height: 48))
        state.addAnnotation(text)
        let originalRevision = state.revisionID
        XCTAssertFalse(state.applyTextBackgroundToSelected(text.backgroundColor))
        XCTAssertEqual(state.revisionID, originalRevision)
        let blue = CapturePalette.softBlue.withAlphaComponent(0.75)
        XCTAssertTrue(state.applyTextBackgroundToSelected(blue))
        XCTAssertEqual(text.textColor, CapturePalette.softRed)
        XCTAssertTrue(state.undo())
        let restored = try XCTUnwrap(state.annotation(with: text.id) as? TextAnnotation)
        XCTAssertEqual(restored.backgroundColor.usingColorSpace(.sRGB), NSColor.black.withAlphaComponent(0.5).usingColorSpace(.sRGB))
        XCTAssertTrue(state.redo())
        XCTAssertEqual((state.annotation(with: text.id) as? TextAnnotation)?.backgroundColor, blue)
        XCTAssertTrue(state.applyTextBackgroundToSelected(blue.withAlphaComponent(0)))
        XCTAssertFalse((state.annotation(with: text.id) as! TextAnnotation).drawsBackground)
        XCTAssertTrue(state.undo())
        XCTAssertTrue((state.annotation(with: text.id) as! TextAnnotation).drawsBackground)
        XCTAssertEqual((state.annotation(with: text.id) as? TextAnnotation)?.backgroundColor, blue)
    }

    func testTextBackgroundDoesNotChangeOtherAnnotations() {
        let state = AnnotationDocumentState()
        let rectangle = RectangleAnnotation(bounds: CGRect(x: 10, y: 10, width: 120, height: 48))
        state.addAnnotation(rectangle)
        let revision = state.revisionID
        XCTAssertFalse(state.applyTextBackgroundToSelected(.white))
        XCTAssertEqual(state.revisionID, revision)
        state.selectedAnnotationID = nil
        XCTAssertFalse(state.applyTextBackgroundToSelected(.black))
        XCTAssertEqual(state.revisionID, revision)
    }

    func testTextBackgroundOpacityCompositesIntoFlattenedImage() throws {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 100, height: 100, color: .white))
        state.addAnnotation(TextAnnotation(bounds: CGRect(x: 10, y: 10, width: 80, height: 80), text: ""))
        for opacity: CGFloat in [0, 0.25, 0.5, 0.75, 1] {
            state.applyTextBackgroundToSelected(NSColor.black.withAlphaComponent(opacity))
            let flattened = try XCTUnwrap(state.flattenedImage())
            // Read the renderer's sRGB samples directly, avoiding colorAt's colour-space conversion.
            let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(flattened.cgImageForRendering()))
            var pixel = [UInt](repeating: 0, count: 4)
            bitmap.getPixel(&pixel, atX: 50, y: 50)
            for channel in pixel.prefix(3) {
                XCTAssertEqual(CGFloat(channel) / 255, 1 - opacity, accuracy: 0.01)
            }
            XCTAssertEqual(pixel[3], 255)
        }
    }

    func testSelectionHandleGeometryForRectangle() {
        let rectangle = RectangleAnnotation(bounds: CGRect(x: 20, y: 30, width: 100, height: 80))
        let handles = Dictionary(uniqueKeysWithValues: AnnotationSelectionGeometry.handleCenters(for: rectangle))
        XCTAssertEqual(handles[.topLeft], CGPoint(x: 20, y: 110))
        XCTAssertEqual(handles[.right], CGPoint(x: 120, y: 70))
        XCTAssertEqual(AnnotationSelectionGeometry.hitHandle(at: CGPoint(x: 121, y: 69), annotation: rectangle, hitRadius: 5), .right)
    }

    func testFittingTextBoundsPreservesSizeAndKeepsAllEdgesInsideImage() {
        let image = CGRect(x: 0, y: 0, width: 200, height: 100)
        XCTAssertEqual(CGRect(x: 190, y: 95, width: 120, height: 60).fitted(inside: image),
                       CGRect(x: 80, y: 40, width: 120, height: 60))
        XCTAssertEqual(CGRect(x: -20, y: -30, width: 120, height: 60).fitted(inside: image),
                       CGRect(x: 0, y: 0, width: 120, height: 60))
        XCTAssertEqual(CGRect(x: 150, y: 50, width: 400, height: 200).fitted(inside: image), image)
    }

    func testExpandedCanvasIncludesNegativeAndPositiveTextBoundsInOutput() throws {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 100, height: 80, color: .blue))
        state.addAnnotation(TextAnnotation(bounds: CGRect(x: -30, y: -20, width: 20, height: 10), text: "", backgroundColor: .red))
        state.addAnnotation(TextAnnotation(bounds: CGRect(x: 110, y: 90, width: 20, height: 10), text: "", backgroundColor: .red))
        XCTAssertEqual(state.canvasBounds, CGRect(x: -30, y: -20, width: 160, height: 120))
        let output = try XCTUnwrap(state.flattenedImage())
        XCTAssertEqual(output.size, NSSize(width: 160, height: 120))
        let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(output.cgImageForRendering()))
        func pixel(_ x: Int, _ y: Int) -> [UInt] {
            var result = [UInt](repeating: 0, count: 4)
            bitmap.getPixel(&result, atX: x, y: y)
            return result
        }
        // Output bitmap rows run top to bottom. Both formerly clipped annotations survive.
        XCTAssertEqual(pixel(10, 115), [255, 0, 0, 255])
        XCTAssertEqual(pixel(150, 5), [255, 0, 0, 255])
        XCTAssertEqual(pixel(70, 55), [0, 0, 255, 255])
        XCTAssertEqual(pixel(5, 60)[3], 0)
        for format: RasterImageFormat in [.png, .jpeg] {
            let data = try XCTUnwrap(state.imageData(format: format))
            let decoded = try XCTUnwrap(NSBitmapImageRep(data: data))
            XCTAssertEqual(decoded.pixelsWide, 160)
            XCTAssertEqual(decoded.pixelsHigh, 120)
        }
        XCTAssertTrue(state.undo())
        XCTAssertEqual(state.canvasBounds, CGRect(x: -30, y: -20, width: 130, height: 100))
        XCTAssertTrue(state.redo())
        XCTAssertEqual(state.canvasBounds.size, CGSize(width: 160, height: 120))
    }

    func testExpandedCanvasIncludesShapeStrokesAndShrinksAfterDeletion() {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 100, height: 100, color: .white))
        state.addAnnotation(RectangleAnnotation(bounds: CGRect(x: 90, y: 90, width: 20, height: 20), strokeWidth: 12))
        XCTAssertEqual(state.canvasBounds, CGRect(x: 0, y: 0, width: 117, height: 117))
        state.deleteSelectedAnnotation()
        XCTAssertEqual(state.canvasBounds, CGRect(x: 0, y: 0, width: 100, height: 100))
    }

    func testArrowEndpointHandleHitTesting() {
        let arrow = ArrowAnnotation(start: CGPoint(x: 10, y: 20), end: CGPoint(x: 100, y: 140))
        XCTAssertEqual(AnnotationSelectionGeometry.hitHandle(at: CGPoint(x: 12, y: 22), annotation: arrow, hitRadius: 6), .arrowStart)
        XCTAssertEqual(AnnotationSelectionGeometry.hitHandle(at: CGPoint(x: 98, y: 138), annotation: arrow, hitRadius: 6), .arrowEnd)
        XCTAssertNil(AnnotationSelectionGeometry.hitHandle(at: CGPoint(x: 50, y: 50), annotation: arrow, hitRadius: 6))
    }

    func testResizingRectangleHandleUpdatesBoundsPredictably() {
        let rect = CGRect(x: 20, y: 30, width: 100, height: 80)
        let resized = AnnotationSelectionGeometry.resizedRect(rect, moving: .bottomRight, to: CGPoint(x: 150, y: 10))
        XCTAssertEqual(resized, CGRect(x: 20, y: 10, width: 130, height: 100))
    }

    func testStateCanResizeArrowEndpointAndUndoIt() {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 200, height: 200, color: .white))
        let arrow = ArrowAnnotation(start: CGPoint(x: 20, y: 20), end: CGPoint(x: 100, y: 100))
        state.addAnnotation(arrow)
        XCTAssertTrue(state.resizeSelected(handle: .arrowEnd, to: CGPoint(x: 160, y: 80)))
        XCTAssertEqual(arrow.end, CGPoint(x: 160, y: 80))
        XCTAssertTrue(state.undo())
        let restored = state.annotations.first as? ArrowAnnotation
        XCTAssertEqual(restored?.end, CGPoint(x: 100, y: 100))
    }

    func testColorAndThicknessApplyToSelectedAnnotationAndUndo() {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 200, height: 200, color: .white))
        let rectangle = RectangleAnnotation(bounds: CGRect(x: 20, y: 30, width: 100, height: 80))
        state.addAnnotation(rectangle)
        XCTAssertTrue(state.applyColorToSelected(CapturePalette.softBlue))
        XCTAssertEqual(rectangle.strokeColor.usingColorSpace(.sRGB), CapturePalette.softBlue.usingColorSpace(.sRGB))
        XCTAssertTrue(state.applyThicknessToSelected(14))
        XCTAssertEqual(rectangle.strokeWidth, 14)
        XCTAssertTrue(state.undo())
        XCTAssertEqual(rectangle.strokeWidth, 14)
        XCTAssertEqual((state.annotations.first as? RectangleAnnotation)?.strokeWidth, 6)
    }

    func testApplyingSameStyleDoesNotCreateUndoEntry() {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 200, height: 200, color: .white))
        state.addAnnotation(RectangleAnnotation(bounds: CGRect(x: 20, y: 30, width: 100, height: 80)))

        XCTAssertFalse(state.applyColorToSelected(CapturePalette.softRed))
        XCTAssertFalse(state.applyThicknessToSelected(6))
        XCTAssertTrue(state.undo())
        XCTAssertEqual(state.annotations.count, 0)
    }

    func testPaletteContainsSevenSoftColors() {
        XCTAssertEqual(CapturePalette.all.map(\.name), ["Red", "Blue", "Green", "Orange", "Yellow", "White", "Black"])
    }

    func testAnnotationOrderingReturnsTopmostHit() {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 200, height: 200, color: .white))
        let bottom = RectangleAnnotation(bounds: CGRect(x: 20, y: 20, width: 120, height: 120))
        let top = BlurAnnotation(bounds: CGRect(x: 30, y: 30, width: 80, height: 80))
        state.addAnnotation(bottom)
        state.addAnnotation(top)
        XCTAssertEqual(state.annotation(at: CGPoint(x: 50, y: 50))?.id, top.id)
    }

    func testDeleteSelectedAnnotationRevealsLowerAnnotation() {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 200, height: 200, color: .white))
        let bottom = RectangleAnnotation(bounds: CGRect(x: 20, y: 20, width: 120, height: 120))
        let top = BlurAnnotation(bounds: CGRect(x: 30, y: 30, width: 80, height: 80))
        state.addAnnotation(bottom)
        state.addAnnotation(top)
        state.deleteSelectedAnnotation()
        XCTAssertEqual(state.annotations.count, 1)
        XCTAssertEqual(state.annotation(at: CGPoint(x: 25, y: 25))?.id, bottom.id)
    }

    func testCropBeyondImageRetainsAnnotationPixels() throws {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 100, height: 100, color: .white))
        state.addAnnotation(RectangleAnnotation(bounds: CGRect(x: -60, y: 20, width: 80, height: 60),
                                                strokeColor: .red, strokeWidth: 8))
        let canvas = state.canvasBounds
        state.setCropRect(canvas.insetBy(dx: -10, dy: -10))
        XCTAssertEqual(state.cropRect, canvas)
        state.setCropRect(nil)

        state.applyCrop(CGRect(x: -62, y: 30, width: 40, height: 40))
        XCTAssertEqual(state.imageSize, CGSize(width: 40, height: 40))
        let image = try XCTUnwrap(state.flattenedImage())
        XCTAssertGreaterThan(try XCTUnwrap(image.sampleColor(x: 2, y: 20)).alphaComponent, 0.9)
        XCTAssertEqual(try XCTUnwrap(image.sampleColor(x: 30, y: 20)).alphaComponent, 0)
        XCTAssertTrue(state.undo())
        XCTAssertEqual(state.canvasBounds, canvas)
    }

    func testCropRectIsClampedToImageBounds() {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 300, height: 200, color: .white))
        state.setCropRect(CGRect(x: -50, y: 20, width: 500, height: 300))
        XCTAssertEqual(state.cropRect, CGRect(x: 0, y: 20, width: 300, height: 180))
    }

    func testFlattenedExportUsesCropDimensions() throws {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 300, height: 200, color: .white))
        state.addAnnotation(RectangleAnnotation(bounds: CGRect(x: 10, y: 10, width: 80, height: 60)))
        state.setCropRect(CGRect(x: 10, y: 20, width: 120, height: 90))
        let flattened = try XCTUnwrap(state.flattenedImage())
        XCTAssertEqual(flattened.size, NSSize(width: 120, height: 90))
        XCTAssertNotNil(state.jpegData())
    }

    func testFlattenedExportUsesDifferentCropDimensions() throws {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 240, height: 180, color: .white))
        state.setCropRect(CGRect(x: 40, y: 30, width: 90, height: 70))
        let flattened = try XCTUnwrap(state.flattenedImage())
        XCTAssertEqual(flattened.size, NSSize(width: 90, height: 70))
    }

    func testPNGEncodingPreservesImageDimensionsAndTransparency() throws {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 80, height: 60, color: .clear))

        let data = try XCTUnwrap(state.imageData(format: .png))
        let decoded = try XCTUnwrap(NSImage(data: data))
        XCTAssertEqual(decoded.size, NSSize(width: 80, height: 60))
        XCTAssertEqual(try XCTUnwrap(decoded.sampleColor(x: 40, y: 30)).alphaComponent, 0, accuracy: 0.001)
    }

    func testIndividualAnnotationsCopyWithoutSourceOrOtherObjects() throws {
        let objects: [Annotation] = [
            ArrowAnnotation(start: CGPoint(x: -80, y: -50), end: CGPoint(x: 130, y: 90), color: .red, strokeWidth: 32),
            ArrowAnnotation(start: CGPoint(x: 100, y: 50), end: CGPoint(x: -100, y: 50), color: .red),
            ArrowAnnotation(start: CGPoint(x: 50, y: 100), end: CGPoint(x: 50, y: -100), color: .red),
            RectangleAnnotation(bounds: CGRect(x: -20, y: -30, width: 140, height: 80), strokeColor: .red, strokeWidth: 32),
            EllipseAnnotation(bounds: CGRect(x: 20, y: 30, width: 140, height: 80), strokeColor: .red, strokeWidth: 24),
            TextAnnotation(bounds: CGRect(x: -100, y: -80, width: 240, height: 100), text: "Copy me", fontSize: 32,
                           textColor: .red, drawsBackground: false),
            TextAnnotation(bounds: CGRect(x: 400, y: 400, width: 240, height: 100), text: "Box", fontSize: 32,
                           textColor: .red, backgroundColor: .red.withAlphaComponent(0.5))
        ]
        for object in objects {
            let state = AnnotationDocumentState()
            state.load(image: solidImage(width: 200, height: 150, color: .blue))
            state.addAnnotation(RectangleAnnotation(bounds: CGRect(x: -100, y: -100, width: 500, height: 500), strokeColor: .blue, strokeWidth: 50))
            state.addAnnotation(object)
            let revision = state.revisionID
            let originalBounds = object.bounds
            let png = try XCTUnwrap(state.selectedAnnotationPNGData())
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: png))
            let expected = object.renderedBounds.insetBy(dx: -1, dy: -1).integral
            XCTAssertEqual(bitmap.pixelsWide, Int(expected.width))
            XCTAssertEqual(bitmap.pixelsHigh, Int(expected.height))
            XCTAssertTrue(bitmap.hasAlpha)
            var painted = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    var pixel = [UInt](repeating: 0, count: 4)
                    bitmap.getPixel(&pixel, atX: x, y: y)
                    if x == 0 || y == 0 || x == bitmap.pixelsWide - 1 || y == bitmap.pixelsHigh - 1 {
                        XCTAssertEqual(pixel[3], 0, "Paint must not touch the output edge")
                    }
                    if pixel[3] > 0 {
                        painted += 1
                        XCTAssertEqual(pixel[2], 0, "Blue source and other annotations must not be copied")
                    }
                }
            }
            XCTAssertGreaterThan(painted, 20)
            XCTAssertEqual(state.revisionID, revision)
            XCTAssertEqual(state.selectedAnnotationID, object.id)
            XCTAssertEqual(object.bounds, originalBounds)
            XCTAssertTrue(state.undo())
            XCTAssertEqual(state.annotations.count, 1, "Copy must not add undo history")
        }
    }

    func testAnnotationCopyWithoutSelectionReturnsNoData() {
        let state = AnnotationDocumentState()
        XCTAssertFalse(state.canCopySelectedAnnotation)
        XCTAssertNil(state.selectedAnnotationPNGData())
        state.selectedAnnotationID = UUID()
        XCTAssertNil(state.selectedAnnotationPNGData())
    }

    func testDefaultEncodingIsPNGAndExpandedRegionsRemainTransparent() throws {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 80, height: 60, color: .clear))
        state.addAnnotation(TextAnnotation(bounds: CGRect(x: -30, y: -20, width: 20, height: 10),
                                           text: "", backgroundColor: .red))
        let data = try XCTUnwrap(state.imageData())
        XCTAssertEqual(Array(data.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        let decoded = try XCTUnwrap(NSBitmapImageRep(data: data))
        XCTAssertEqual(decoded.pixelsWide, 110)
        XCTAssertEqual(decoded.pixelsHigh, 80)
        XCTAssertEqual(try XCTUnwrap(decoded.colorAt(x: 5, y: 30)).alphaComponent, 0)
        XCTAssertEqual(try XCTUnwrap(decoded.colorAt(x: 60, y: 30)).alphaComponent, 0)
    }

    func testJPEGBackgroundMatchesVisibleLightDarkAndTintedPixels() throws {
        let colors = [NSColor(srgbRed: 0.92, green: 0.9, blue: 0.86, alpha: 1),
                      NSColor(srgbRed: 0.08, green: 0.1, blue: 0.14, alpha: 1),
                      NSColor(srgbRed: 0.2, green: 0.65, blue: 0.4, alpha: 0.5)]
        for color in colors {
            let context = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(color.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 50, height: 100))
            let state = AnnotationDocumentState()
            state.load(image: NSImage(cgImage: context.makeImage()!, size: CGSize(width: 100, height: 100)))
            let decoded = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(state.imageData(format: .jpeg))))
            // Compare encoded sRGB samples directly; colorAt uses the display's calibrated RGB space.
            var background = [UInt](repeating: 0, count: 4)
            decoded.getPixel(&background, atX: 80, y: 50)
            XCTAssertFalse(decoded.hasAlpha)
            XCTAssertEqual(CGFloat(background[0]) / 255, color.redComponent, accuracy: 0.025)
            XCTAssertEqual(CGFloat(background[1]) / 255, color.greenComponent, accuracy: 0.025)
            XCTAssertEqual(CGFloat(background[2]) / 255, color.blueComponent, accuracy: 0.025)
            let png = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(state.imageData())))
            XCTAssertEqual(try XCTUnwrap(png.colorAt(x: 80, y: 50)).alphaComponent, 0)
        }
    }

    func testAverageVisibleColorWeightsAlphaAndIgnoresEmptyPixels() throws {
        let context = CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(NSColor.red.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 10, height: 20))
        context.setFillColor(NSColor.blue.withAlphaComponent(0.5).cgColor)
        context.fill(CGRect(x: 10, y: 0, width: 10, height: 20))
        let average = try XCTUnwrap(NSColor(cgColor: ImageRenderer.averageVisibleColor(in: context.makeImage()!)))
        XCTAssertEqual(average.redComponent, 2.0 / 3, accuracy: 0.01)
        XCTAssertEqual(average.greenComponent, 0, accuracy: 0.01)
        XCTAssertEqual(average.blueComponent, 1.0 / 3, accuracy: 0.01)
        let empty = AnnotationDocumentState()
        empty.load(image: solidImage(width: 30, height: 20, color: .clear))
        let decoded = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(empty.jpegData())))
        let white = try XCTUnwrap(decoded.colorAt(x: 15, y: 10)?.usingColorSpace(.sRGB))
        XCTAssertEqual(white.redComponent, 1, accuracy: 0.01)
        XCTAssertEqual(white.greenComponent, 1, accuracy: 0.01)
        XCTAssertEqual(white.blueComponent, 1, accuracy: 0.01)
    }

    func testJPEGEncodingProducesDecodableFlattenedImage() throws {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 96, height: 64, color: .systemBlue))
        state.addAnnotation(RectangleAnnotation(bounds: CGRect(x: 10, y: 10, width: 30, height: 20)))

        let data = try XCTUnwrap(state.imageData(format: .jpeg))
        let decoded = try XCTUnwrap(NSImage(data: data))
        XCTAssertEqual(decoded.size, NSSize(width: 96, height: 64))
    }

    func testRevisionReturnsToSavedValueAfterUndoAndRedoRestoresEdit() {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 100, height: 100, color: .white))
        let savedRevision = state.revisionID

        state.addAnnotation(RectangleAnnotation(bounds: CGRect(x: 10, y: 10, width: 30, height: 20)))
        let editedRevision = state.revisionID
        XCTAssertNotEqual(editedRevision, savedRevision)

        XCTAssertTrue(state.undo())
        XCTAssertEqual(state.revisionID, savedRevision)
        XCTAssertTrue(state.redo())
        XCTAssertEqual(state.revisionID, editedRevision)
    }

    func testAppliedBlurPreservesAlphaAndPNGThroughUndoRedo() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 120, height: 80,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(NSColor.red.withAlphaComponent(0.5).cgColor)
        context.fill(CGRect(x: 40, y: 0, width: 40, height: 80))
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 80, y: 0, width: 40, height: 80))
        let state = AnnotationDocumentState()
        state.load(image: NSImage(cgImage: try XCTUnwrap(context.makeImage()), size: CGSize(width: 120, height: 80)))
        let original = try XCTUnwrap(state.imageData())
        state.applyBlur(CGRect(x: 0, y: 20, width: 120, height: 40), radius: 10)
        func checkAlpha() throws {
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(state.imageData(format: .png))))
            for y in [5, 40, 75] {
                XCTAssertEqual(try XCTUnwrap(bitmap.colorAt(x: 10, y: y)).alphaComponent, 0, accuracy: 0.01)
                let translucent = try XCTUnwrap(bitmap.colorAt(x: 60, y: y)?.usingColorSpace(.sRGB))
                XCTAssertEqual(translucent.alphaComponent, 0.5, accuracy: 0.01)
                XCTAssertEqual(translucent.redComponent, 1, accuracy: 0.02)
                XCTAssertEqual(try XCTUnwrap(bitmap.colorAt(x: 100, y: y)).alphaComponent, 1, accuracy: 0.01)
            }
        }
        try checkAlpha()
        XCTAssertTrue(state.undo())
        XCTAssertEqual(state.imageData(), original)
        XCTAssertTrue(state.redo())
        try checkAlpha()
    }

    func testBlurPreviewMatchesCommittedTranslucency() throws {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 80, height: 80, color: NSColor.red.withAlphaComponent(0.5)))
        let rect = CGRect(x: 20, y: 20, width: 40, height: 40)
        let annotation = BlurAnnotation(bounds: rect, radius: 10)
        state.addAnnotation(annotation)
        let preview = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(state.imageData())))
        XCTAssertTrue(state.undo())
        state.applyBlur(rect, radius: 10)
        let committed = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(state.imageData())))
        let previewAlpha = try XCTUnwrap(preview.colorAt(x: 40, y: 40)).alphaComponent
        let committedAlpha = try XCTUnwrap(committed.colorAt(x: 40, y: 40)).alphaComponent
        XCTAssertEqual(previewAlpha, 0.5, accuracy: 0.01)
        XCTAssertEqual(previewAlpha, committedAlpha, accuracy: 0.01)
    }

    func testBlurChangesPixelsInsideBlurRect() throws {
        let state = AnnotationDocumentState()
        state.load(image: checkerboardImage(width: 80, height: 80, blockSize: 4))
        state.addAnnotation(BlurAnnotation(bounds: CGRect(x: 20, y: 10, width: 40, height: 60), radius: 10))
        let flattened = try XCTUnwrap(state.flattenedImage())
        let color = try XCTUnwrap(flattened.sampleColor(x: 40, y: 40))
        let brightness = color.brightnessComponent
        XCTAssertGreaterThan(brightness, 0.08)
        XCTAssertLessThan(brightness, 0.92)
    }

    func testBlurPreservesBrightnessOnSolidColor() throws {
        let sourceColor = NSColor(calibratedRed: 0.44, green: 0.72, blue: 0.96, alpha: 1)
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 120, height: 120, color: sourceColor))
        state.addAnnotation(BlurAnnotation(bounds: CGRect(x: 20, y: 20, width: 80, height: 80), radius: 18))

        let flattened = try XCTUnwrap(state.flattenedImage())
        // Compare sRGB bitmap samples, not display-calibrated NSColor conversions.
        let original = NSBitmapImageRep(cgImage: try XCTUnwrap(state.baseCGImage))
        let rendered = NSBitmapImageRep(cgImage: try XCTUnwrap(flattened.cgImageForRendering()))
        var expected = [UInt](repeating: 0, count: 4)
        var actual = [UInt](repeating: 0, count: 4)
        original.getPixel(&expected, atX: 60, y: 60)
        rendered.getPixel(&actual, atX: 60, y: 60)
        for channel in 0..<3 {
            XCTAssertEqual(Double(actual[channel]) / 255, Double(expected[channel]) / 255, accuracy: 0.02)
        }
        XCTAssertEqual(actual[3], 255)
    }

    func testUndoRemovesMostRecentCommittedOperationAndRedoRestoresIt() {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 200, height: 200, color: .white))
        state.addAnnotation(RectangleAnnotation(bounds: CGRect(x: 10, y: 10, width: 80, height: 60)))
        state.addAnnotation(EllipseAnnotation(bounds: CGRect(x: 40, y: 30, width: 70, height: 50)))

        XCTAssertTrue(state.canUndo)
        XCTAssertTrue(state.undo())
        XCTAssertEqual(state.annotations.count, 1)
        XCTAssertTrue(state.annotations.first is RectangleAnnotation)
        XCTAssertTrue(state.canRedo)

        XCTAssertTrue(state.redo())
        XCTAssertEqual(state.annotations.count, 2)
        XCTAssertTrue(state.annotations.last is EllipseAnnotation)
    }

    func testNewEditAfterUndoClearsRedo() {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 200, height: 200, color: .white))
        state.addAnnotation(RectangleAnnotation(bounds: CGRect(x: 10, y: 10, width: 80, height: 60)))
        state.addAnnotation(EllipseAnnotation(bounds: CGRect(x: 40, y: 30, width: 70, height: 50)))
        XCTAssertTrue(state.undo())
        XCTAssertTrue(state.canRedo)

        state.addAnnotation(ArrowAnnotation(start: CGPoint(x: 20, y: 20), end: CGPoint(x: 140, y: 80)))
        XCTAssertFalse(state.canRedo)
        XCTAssertFalse(state.redo())
        XCTAssertTrue(state.annotations.last is ArrowAnnotation)
    }

    func testApplyCropImmediatelyChangesWorkingImageDimensionsAndUndoRestoresThem() throws {
        let state = AnnotationDocumentState()
        state.load(image: solidImage(width: 240, height: 180, color: .white))
        state.addAnnotation(RectangleAnnotation(bounds: CGRect(x: 20, y: 20, width: 80, height: 60)))

        state.applyCrop(CGRect(x: 40, y: 30, width: 90, height: 70))
        XCTAssertEqual(state.imageSize, CGSize(width: 90, height: 70))
        XCTAssertNil(state.cropRect)
        XCTAssertEqual(state.annotations.count, 0)
        let flattened = try XCTUnwrap(state.flattenedImage())
        XCTAssertEqual(flattened.size, NSSize(width: 90, height: 70))

        XCTAssertTrue(state.undo())
        XCTAssertEqual(state.imageSize, CGSize(width: 240, height: 180))
        XCTAssertEqual(state.annotations.count, 1)
    }

    func testViewportTransformRoundTripsImageAndViewCoordinates() {
        let viewport = ViewportTransform(zoom: 2.5, imageOrigin: CGPoint(x: 40, y: 80))
        let imagePoint = CGPoint(x: 120, y: 44)
        let viewPoint = viewport.viewPoint(forImagePoint: imagePoint)
        XCTAssertEqual(viewPoint.x, 340, accuracy: 0.001)
        XCTAssertEqual(viewPoint.y, 190, accuracy: 0.001)
        let roundTrip = viewport.imagePoint(forViewPoint: viewPoint)
        XCTAssertEqual(roundTrip.x, imagePoint.x, accuracy: 0.001)
        XCTAssertEqual(roundTrip.y, imagePoint.y, accuracy: 0.001)
    }

    func testViewportZoomPreservesFocalImagePoint() {
        let viewport = ViewportTransform(zoom: 1, imageOrigin: CGPoint(x: 20, y: 30))
        let focalViewPoint = CGPoint(x: 220, y: 130)
        let before = viewport.imagePoint(forViewPoint: focalViewPoint)
        let zoomed = viewport.zoomed(to: 2, aroundViewPoint: focalViewPoint)
        let after = zoomed.imagePoint(forViewPoint: focalViewPoint)
        XCTAssertEqual(before.x, after.x, accuracy: 0.001)
        XCTAssertEqual(before.y, after.y, accuracy: 0.001)
    }

    private func solidImage(width: Int, height: Int, color: NSColor) -> NSImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return NSImage(cgImage: context.makeImage()!, size: NSSize(width: width, height: height))
    }

    private func checkerboardImage(width: Int, height: Int, blockSize: Int) -> NSImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for y in stride(from: 0, to: height, by: blockSize) {
            for x in stride(from: 0, to: width, by: blockSize) {
                let isLight = ((x / blockSize) + (y / blockSize)).isMultiple(of: 2)
                context.setFillColor((isLight ? NSColor.white : NSColor.black).cgColor)
                context.fill(CGRect(x: x, y: y, width: blockSize, height: blockSize))
            }
        }
        return NSImage(cgImage: context.makeImage()!, size: NSSize(width: width, height: height))
    }
}

private extension NSImage {
    func sampleColor(x: Int, y: Int) -> NSColor? {
        guard let cgImage = cgImageForRendering() else { return nil }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
    }

    func countNonWhitePixels() -> Int {
        guard let cgImage = cgImageForRendering() else { return 0 }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        var count = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.redComponent < 0.98 || color.greenComponent < 0.98 || color.blueComponent < 0.98 {
                    count += 1
                }
            }
        }
        return count
    }
}
