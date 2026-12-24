import AppKit
import XCTest
import CaptureCore

final class CaptureDocumentTests: XCTestCase {
    private var format: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Format")
    }

    private func fixture(_ name: String) -> URL {
        format.appendingPathComponent("examples/\(name).capture")
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    func testPresentationFramesExpandedCanvasAtBothPixelScales() throws {
        let state = AnnotationDocumentState()
        _ = try EditableDocument.open(fixture("arrow"), in: state)
        let bounds = state.canvasBounds
        XCTAssertLessThan(bounds.minX, 0)
        let original = state.imageData()
        let revision = state.revisionID
        for layout in [Presentation.Layout.fit, .wide, .square] {
            let single = try Presentation(bounds: bounds, layout: layout)
            let double = try Presentation(bounds: bounds, layout: layout, retina: true)
            XCTAssertEqual(single.content.size, bounds.size)
            XCTAssertEqual(double.size.width, single.size.width * 2)
            XCTAssertEqual(double.size.height, single.size.height * 2)
            XCTAssertEqual(double.content.width, bounds.width * 2)
            XCTAssertEqual(double.content.height, bounds.height * 2)
            XCTAssertGreaterThan(single.content.minX, 0)
            XCTAssertGreaterThan(single.content.minY, 0)
            if layout == .wide { XCTAssertEqual(single.size.width * 9, single.size.height * 16) }
            if layout == .square { XCTAssertEqual(single.size.width, single.size.height) }
            let png = try XCTUnwrap(NSBitmapImageRep(data: double.png(state)))
            XCTAssertEqual(png.pixelsWide, Int(double.size.width))
            XCTAssertEqual(png.pixelsHigh, Int(double.size.height))
            XCTAssertEqual(png.colorAt(x: 0, y: 0)?.alphaComponent, 1)
        }
        XCTAssertEqual(state.imageData(), original)
        XCTAssertEqual(state.revisionID, revision)
        XCTAssertFalse(state.canUndo)
    }

    func testPresentationBackgroundsAndLimits() throws {
        let state = AnnotationDocumentState()
        _ = try EditableDocument.open(fixture("styles"), in: state)
        let light = try Presentation(bounds: state.canvasBounds, background: .light)
        let dark = try Presentation(bounds: state.canvasBounds, background: .dark)
        let first = NSBitmapImageRep(cgImage: try light.render(state))
        let second = NSBitmapImageRep(cgImage: try dark.render(state))
        XCTAssertGreaterThan(try XCTUnwrap(first.colorAt(x: 0, y: 0)).redComponent, 0.9)
        XCTAssertLessThan(try XCTUnwrap(second.colorAt(x: 0, y: 0)).redComponent, 0.2)
        XCTAssertEqual(first.colorAt(x: first.pixelsWide / 2, y: first.pixelsHigh / 2),
                       second.colorAt(x: second.pixelsWide / 2, y: second.pixelsHigh / 2))
        let wide = CGRect(x: 0, y: 0, width: 9000, height: 1000)
        XCTAssertNoThrow(try Presentation(bounds: wide))
        XCTAssertThrowsError(try Presentation(bounds: wide, retina: true))
        XCTAssertThrowsError(try Presentation(bounds: wide, layout: .square))
        XCTAssertThrowsError(try Presentation(bounds: .zero))
    }

    func testInPlaceRedactionSavesOnlyBlackenedBaseAndRetainsEditableMarks() throws {
        let state = AnnotationDocumentState()
        let url = try temporaryDirectory().appendingPathComponent("working.capture")
        try FileManager.default.copyItem(at: fixture("styles"), to: url)
        let document = try EditableDocument.open(url, in: state)
        let marks = state.annotations
        let original = try CapturePackage(reading: url)
        state.applyBlur(CGRect(x: 10, y: 10, width: 35, height: 20))
        state.applyBlur(CGRect(x: 90, y: 40, width: 50, height: 40))
        state.selectedAnnotationID = marks[0].id
        state.deleteSelectedAnnotation()
        XCTAssertTrue(state.undo())
        let selected = state.annotations[0]
        try state.makeBlursPermanent()
        XCTAssertTrue(state.annotations[0] === selected)
        XCTAssertFalse(state.undo() || state.redo())
        XCTAssertTrue(state.blurRegions.isEmpty)
        XCTAssertEqual(try CapturePackage(reading: url), original)
        try document.save(state)
        let saved = try CapturePackage(reading: url)
        XCTAssertNotEqual(saved.sourcePNG, original.sourcePNG)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: saved.sourcePNG))
        for (x, y) in [(12, 80), (110, 28)] {
            let pixel = try XCTUnwrap(bitmap.colorAt(x: x, y: y))
            XCTAssertEqual([pixel.redComponent, pixel.greenComponent, pixel.blueComponent, pixel.alphaComponent], [0, 0, 0, 1])
        }
        let reopened = AnnotationDocumentState()
        _ = try EditableDocument.open(url, in: reopened)
        XCTAssertEqual(reopened.annotations.map(\.id), marks.map(\.id))
        reopened.selectedAnnotationID = marks[0].id
        reopened.deleteSelectedAnnotation()
        XCTAssertEqual(reopened.annotations.count, marks.count - 1)
        XCTAssertTrue(reopened.undo())
        XCTAssertFalse(reopened.undo())
        XCTAssertEqual(reopened.imageData(), state.imageData())
    }

    func testBlurRegionsFollowCropAndResetWithSource() throws {
        let state = AnnotationDocumentState()
        _ = try EditableDocument.open(fixture("styles"), in: state)
        let original = try XCTUnwrap(state.baseCGImage)
        let area = CGRect(x: 10, y: 10, width: 40, height: 20)
        state.applyBlur(area)
        state.applyBlur(CGRect(x: 100, y: 50, width: 30, height: 25))
        state.applyCrop(CGRect(x: 20, y: 5, width: 60, height: 50))
        XCTAssertEqual(state.blurRegions, [CGRect(x: 0, y: 5, width: 30, height: 20)])
        XCTAssertTrue(state.undo())
        XCTAssertEqual(state.blurRegions.count, 2)
        try state.replaceSourceImage(original)
        XCTAssertTrue(state.blurRegions.isEmpty)
        XCTAssertTrue(state.undo())
        XCTAssertEqual(state.blurRegions.first, area)
        _ = try EditableDocument.open(fixture("styles"), in: state)
        XCTAssertTrue(state.blurRegions.isEmpty)
        XCTAssertThrowsError(try ImageRenderer.redactedCopy(of: state, covering: state.blurRegions))
    }

    func testRedactedCopyDiscardsHiddenPixelsTextAndHistory() throws {
        let folder = try temporaryDirectory()
        var baseline: [Data]?
        for secret in ["PRIVATE-A", "PRIVATE-B"] {
            let context = try XCTUnwrap(CGContext(data: nil, width: 240, height: 160,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
            context.setFillColor(gray: secret == "PRIVATE-A" ? 0.2 : 0.8, alpha: 1)
            context.fill(CGRect(x: 20, y: 90, width: 190, height: 50))
            let state = AnnotationDocumentState()
            state.load(image: NSImage(cgImage: try XCTUnwrap(context.makeImage()), size: .zero))
            state.addAnnotation(TextAnnotation(bounds: CGRect(x: 25, y: 95, width: 180, height: 40),
                text: secret, fontSize: 16, textColor: .red, backgroundColor: .clear, drawsBackground: false), select: false)
            state.applyBlur(CGRect(x: 20.4, y: 90.4, width: 95, height: 49.2))
            state.applyBlur(CGRect(x: 115, y: 90, width: 95, height: 50))
            XCTAssertEqual(state.blurRegions.count, 2)
            let original = state.imageData()
            XCTAssertThrowsError(try ImageRenderer.redactedCopy(of: state, covering: [CGRect(x: -1, y: 0, width: 10, height: 10)]))
            let copy = try ImageRenderer.redactedCopy(of: state, covering: state.blurRegions)
            XCTAssertEqual(state.imageData(), original)
            XCTAssertTrue(state.canUndo)
            XCTAssertFalse(copy.undo() || copy.redo())
            XCTAssertTrue(copy.annotations.isEmpty)
            let url = folder.appendingPathComponent(secret + ".capture")
            _ = try EditableDocument.create(url, from: copy)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.path).sorted(), ["document.json", "source.png"])
            let package = try CapturePackage(reading: url)
            XCTAssertTrue(package.document.annotations.isEmpty)
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: package.sourcePNG))
            for y in 0..<160 {
                for x in 0..<240 {
                    let color = try XCTUnwrap(bitmap.colorAt(x: x, y: y))
                    let expected: CGFloat = (20..<210).contains(x) && (20..<70).contains(y) ? 0 : 1
                    guard color.alphaComponent == 1, color.redComponent == expected,
                          color.blueComponent == expected, color.greenComponent == expected else {
                        return XCTFail("Unexpected pixel at (\(x), \(y))")
                    }
                }
            }
            let reopened = AnnotationDocumentState()
            _ = try EditableDocument.open(url, in: reopened)
            XCTAssertFalse(reopened.canUndo || reopened.canRedo)
            let rendered = try EditableDocument.renderPNG(url)
            XCTAssertEqual(reopened.imageData(), rendered)
            let outputs = [package.sourcePNG, try Data(contentsOf: url.appendingPathComponent("document.json")), rendered]
            if let baseline { XCTAssertEqual(outputs, baseline) }
            baseline = outputs
        }
    }

    func testComparisonCopiesSharedIDsAndRoundTripsEditableLabels() throws {
        let input = try ImageComparison.Input(packageAt: fixture("arrow"))
        let comparison = try ImageComparison(before: input, after: input)
        let url = try temporaryDirectory().appendingPathComponent("pair.capture")
        try comparison.write(to: url)
        XCTAssertThrowsError(try comparison.write(to: url))
        let state = AnnotationDocumentState()
        _ = try EditableDocument.open(url, in: state)
        XCTAssertEqual(Set(state.annotations.map(\.id)).count, 4)
        XCTAssertEqual(state.annotations.compactMap { ($0 as? TextAnnotation)?.text }, ["Before", "After"])
        XCTAssertEqual(state.imageData(), try EditableDocument.renderPNG(url))
        XCTAssertEqual(state.imageData(), comparison.makeState().imageData())
    }

    func testComparisonAlignsUnequalImagesAndLimitsCombinedSize() throws {
        func input(_ width: Int, _ height: Int) throws -> ImageComparison.Input {
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(gray: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return try .init(image: XCTUnwrap(context.makeImage()))
        }
        let wide = try input(9000, 1)
        XCTAssertThrowsError(try ImageComparison(before: wide, after: wide))
        let pair = try ImageComparison(before: input(200, 100), after: input(120, 50))
        let base = try XCTUnwrap(pair.makeState().baseCGImage)
        let pixels = NSBitmapImageRep(cgImage: base)
        func blackRows(_ x: Int) -> [Int] {
            (0..<base.height).filter { pixels.colorAt(x: x, y: $0)!.redComponent < 0.1 }
        }
        XCTAssertEqual(blackRows(50).count, 100)
        XCTAssertEqual(blackRows(260).count, 50)
        XCTAssertEqual(blackRows(50).first, blackRows(260).first)
    }

    func testOversizedCanvasDoesNotReplaceCurrentDocument() throws {
        let state = AnnotationDocumentState()
        _ = try EditableDocument.open(fixture("styles"), in: state)
        let revision = state.revisionID
        let ids = state.annotations.map(\.id)
        var large = try CapturePackage(reading: fixture("arrow"))
        large.document.annotations[0].shape = .arrow(start: .init(x: -32000, y: 0),
                                                      end: .init(x: 0, y: 0), strokeWidth: 4)
        let url = try temporaryDirectory().appendingPathComponent("wide.capture")
        try large.write(to: url)
        XCTAssertThrowsError(try EditableDocument.open(url, in: state))
        XCTAssertEqual(state.revisionID, revision)
        XCTAssertEqual(state.annotations.map(\.id), ids)
    }

    func testWidthFitPreservesTopLeftCoordinatesAndUndo() throws {
        func pixels(_ width: Int, _ height: Int) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(NSColor.blue.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return try XCTUnwrap(context.makeImage())
        }
        let state = AnnotationDocumentState()
        let original = CGSize(width: 640, height: 400)
        state.load(image: NSImage(cgImage: try pixels(640, 400), size: original))
        state.addAnnotation(StepAnnotation(center: CGPoint(x: 100, y: 340), number: 1))
        let url = try temporaryDirectory().appendingPathComponent("fit.capture")
        let file = try EditableDocument.create(url, from: state)
        let marks = try CapturePackage(reading: url).document
        for (width, height, expectedHeight) in [(1200, 900, 480), (1280, 800, 400), (640, 300, 300), (300, 200, 427)] {
            let previousSize = state.imageSize
            try state.replaceSourceImage(pixels(width, height), fitToWidth: true)
            XCTAssertEqual(state.imageSize, CGSize(width: 640, height: expectedHeight))
            XCTAssertEqual(state.baseCGImage?.height, expectedHeight)
            try file.save(state)
            XCTAssertEqual(try CapturePackage(reading: url).document, marks)
            XCTAssertTrue(state.undo())
            XCTAssertEqual(state.imageSize, previousSize)
            XCTAssertTrue(state.redo())
            XCTAssertEqual(state.imageSize.height, CGFloat(expectedHeight))
        }
        let revision = state.revisionID
        XCTAssertThrowsError(try state.replaceSourceImage(pixels(1, 1000), fitToWidth: true))
        XCTAssertEqual(state.revisionID, revision)
    }

    func testReplaceSourcePreservesMarksAndSavesOnlyNewPixels() throws {
        let state = AnnotationDocumentState()
        let root = try temporaryDirectory()
        try FileManager.default.copyItem(at: fixture("styles"), to: root.appendingPathComponent("edit.capture"))
        let url = root.appendingPathComponent("edit.capture")
        let file = try EditableDocument.open(url, in: state)
        let original = try CapturePackage(reading: url)
        let originalExport = try XCTUnwrap(state.imageData())
        let selected = state.annotations[0].id
        state.selectedAnnotationID = selected
        let before = state.revisionID
        func pixels(_ width: Int) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: 96, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(NSColor.black.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: width, height: 96))
            return try XCTUnwrap(context.makeImage())
        }
        XCTAssertThrowsError(try state.replaceSourceImage(pixels(175)))
        XCTAssertEqual(state.revisionID, before)
        XCTAssertFalse(state.canUndo)
        XCTAssertEqual(state.imageData(), originalExport)
        try state.replaceSourceImage(pixels(176))
        XCTAssertNotEqual(state.revisionID, before)
        XCTAssertEqual(state.selectedAnnotationID, selected)
        let replaced = try XCTUnwrap(state.imageData())
        XCTAssertNotEqual(replaced, originalExport)
        XCTAssertTrue(state.undo())
        XCTAssertEqual(state.imageData(), originalExport)
        XCTAssertEqual(state.revisionID, before)
        XCTAssertTrue(state.redo())
        XCTAssertEqual(state.imageData(), replaced)
        try file.save(state)
        let saved = try CapturePackage(reading: url)
        XCTAssertEqual(saved.document, original.document)
        XCTAssertNotEqual(saved.sourcePNG, original.sourcePNG)
        XCTAssertEqual(try EditableDocument.renderPNG(url), replaced)
        XCTAssertTrue(state.undo())
        try file.save(state)
        XCTAssertEqual(try EditableDocument.renderPNG(url), originalExport)
    }

    func testCommittedCropReplacesPackageSource() throws {
        let state = AnnotationDocumentState()
        _ = try EditableDocument.open(fixture("styles"), in: state)
        let url = try temporaryDirectory().appendingPathComponent("crop.capture")
        let file = try EditableDocument.create(url, from: state)
        state.applyCrop(CGRect(x: 0, y: 0, width: 80, height: 60))
        try file.save(state)
        let saved = try CapturePackage(reading: url)
        XCTAssertEqual(saved.width, 80)
        XCTAssertEqual(saved.height, 60)
        XCTAssertTrue(saved.document.annotations.isEmpty)
    }

    func testStepEditingAndPersistence() throws {
        let state = AnnotationDocumentState()
        _ = try EditableDocument.open(fixture("arrow"), in: state)
        let step = StepAnnotation(center: CGPoint(x: 20, y: 32), number: 1)
        state.addAnnotation(step)
        XCTAssertEqual(state.nextStepNumber, 2)
        XCTAssertTrue(state.applyColorToSelected(.blue))
        XCTAssertTrue(state.applyThicknessToSelected(64))
        XCTAssertTrue(state.undo())
        XCTAssertEqual((state.annotations.last as? StepAnnotation)?.diameter, 52)
        XCTAssertTrue(state.redo())
        let url = try temporaryDirectory().appendingPathComponent("steps.capture")
        _ = try EditableDocument.create(url, from: state)
        let reopened = AnnotationDocumentState()
        _ = try EditableDocument.open(url, in: reopened)
        let saved = try XCTUnwrap(reopened.annotation(with: step.id) as? StepAnnotation)
        XCTAssertEqual(saved.number, 1)
        XCTAssertEqual(saved.center, step.center)
        XCTAssertEqual(saved.diameter, 64)
        XCTAssertEqual(try XCTUnwrap(saved.color.usingColorSpace(.sRGB)).blueComponent, 1, accuracy: 0.01)
        saved.number = 0
        XCTAssertThrowsError(try EditableDocument.create(url.deletingLastPathComponent().appendingPathComponent("bad.capture"), from: reopened))
    }

    func testHeadlessPNGMatchesNativeAcrossAllMarkTypes() throws {
        // Arrow crosses the source edge, styles exercises text layout and steps uses Core Text.
        for name in ["arrow", "styles", "steps"] {
            let url = fixture(name)
            let editor = AnnotationDocumentState()
            _ = try EditableDocument.open(url, in: editor)
            let native = try XCTUnwrap(editor.imageData())
            let headless = try EditableDocument.renderPNG(url)
            XCTAssertEqual(headless, native, "PNG mismatch for \(name)")
        }
    }

    func testNativeSaveAndReopen() throws {
        let root = try temporaryDirectory()
        for name in ["arrow", "styles"] {
            let state = AnnotationDocumentState()
            _ = try EditableDocument.open(fixture(name), in: state)
            let url = root.appendingPathComponent(name + ".capture")
            let file = try EditableDocument.create(url, from: state)
            let reopened = AnnotationDocumentState()
            let other = try EditableDocument.open(url, in: reopened)
            XCTAssertEqual(state.annotations.map(\.id), reopened.annotations.map(\.id))
            XCTAssertEqual(state.imageData(), reopened.imageData())
            let png = try CapturePackage(reading: url).sourcePNG
            state.annotations[0].moveBy(dx: 5, dy: -1)
            try file.save(state)
            XCTAssertThrowsError(try other.save(reopened))
            try file.save(state)
            XCTAssertEqual(try CapturePackage(reading: url).sourcePNG, png)
            _ = try EditableDocument.open(url, in: reopened)
            XCTAssertEqual(state.annotations[0].bounds, reopened.annotations[0].bounds)
        }
    }

    func testV1FixturesPreserveEveryMarkImageAndOrder() throws {
        let root = try temporaryDirectory()
        for name in ["arrow", "styles"] {
            let package = try CapturePackage(reading: fixture(name))
            XCTAssertEqual(package.width, 176)
            XCTAssertEqual(package.height, 96)
            XCTAssertEqual(package.document.annotations.count, name == "arrow" ? 1 : 4)
            let destination = root.appendingPathComponent("\(name).capture")
            try package.write(to: destination)
            let copy = try CapturePackage(reading: destination)
            XCTAssertEqual(package, copy)
            XCTAssertEqual(try package.document.json(), try copy.document.json())
            XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("source.png")), package.sourcePNG)
        }
    }

    func testMoveArrowWithoutChangingSourceOrReplacingOriginal() throws {
        let root = try temporaryDirectory()
        let original = try CapturePackage(reading: fixture("arrow"))
        var moved = original
        let mark = moved.document.annotations[0]
        XCTAssertEqual(mark.shape, .arrow(start: .init(x: -12, y: 12.5), end: .init(x: 130, y: 48), strokeWidth: 4))
        moved.document.annotations[0].shape = .arrow(start: .init(x: -12, y: 12.5),
                                                      end: .init(x: 138, y: 48), strokeWidth: 4)
        let url = root.appendingPathComponent("moved.capture")
        try moved.write(to: url)
        XCTAssertThrowsError(try original.write(to: url))
        let saved = try CapturePackage(reading: url)
        XCTAssertEqual(saved, moved)
        XCTAssertEqual(saved.document.annotations[0].id, mark.id)
        XCTAssertEqual(saved.sourcePNG, original.sourcePNG)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["moved.capture"])
    }

    func testVersionDispatchAndClosedObjects() throws {
        let future = try Data(contentsOf: format.appendingPathComponent("invalid/future.json"))
        XCTAssertThrowsError(try CaptureDocument(json: future)) {
            XCTAssertEqual($0 as? CaptureDocumentError, .unsupportedVersion(2))
        }
        XCTAssertThrowsError(try CaptureDocument(json: Data(#"{"version":1,"annotations":[],}"#.utf8)))
        XCTAssertThrowsError(try CaptureDocument(json: Data(#"{"version":1,"annotations":[],"version":1}"#.utf8)))
        let styles = try String(contentsOf: fixture("styles").appendingPathComponent("document.json"), encoding: .utf8)
        for replacement in [#""font": "Missing", "fontSize""#, #""fontSize": 10, "fontSize""#] {
            let bad = styles.replacingOccurrences(of: #""fontSize""#, with: replacement)
            XCTAssertThrowsError(try CaptureDocument(json: Data(bad.utf8)))
        }
        for (key, value) in [("ellipse", "futureShape"), ("#2867DFFF", "blue"), ("16,", "0,"),
                             (#""x": 20"#, #""x": 20, "z": 0"#)] {
            let bad = styles.replacingOccurrences(of: key, with: value)
            XCTAssertThrowsError(try CaptureDocument(json: Data(bad.utf8)))
        }
        XCTAssertThrowsError(try CaptureDocument(json: Data(#"{"annotations":[]}"#.utf8)))
        XCTAssertThrowsError(try CaptureDocument(json: Data(#"{"version":1,"annotations":[],"path":"../x"}"#.utf8)))
        XCTAssertEqual(try CaptureDocument(json: Data(#"{"annotations":[],"version":1}"#.utf8)), CaptureDocument())
    }

    func testUnicodeAndEscapedText() throws {
        let text = #"😃: "quote" \ שָׁלוֹם"# + "\n第二行"
        let doc = CaptureDocument(annotations: [
            .init(color: "#abcd1234", shape: .text(bounds: .init(x: -10, y: 5, width: 11, height: 15),
                                                  text: text, fontSize: 12.5, background: "#00000000"))
        ])
        XCTAssertEqual(try CaptureDocument(json: doc.json()), doc)
    }

    func testWriterValidatesMutationsBeforeCreatingFiles() throws {
        var package = try CapturePackage(reading: fixture("arrow"))
        let mark = package.document.annotations[0]
        package.document.annotations.append(mark)
        let url = try temporaryDirectory().appendingPathComponent("bad.capture")
        XCTAssertThrowsError(try package.write(to: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        for x in [Double.nan, .infinity, 40000, 1] {
            package.document.annotations = [.init(color: mark.color,
                shape: .arrow(start: .init(x: x, y: 2), end: .init(x: 1, y: 2), strokeWidth: 4))]
            XCTAssertThrowsError(try package.document.json())
        }
        package.document.annotations = Array(repeating: mark, count: 4097)
        XCTAssertThrowsError(try package.document.json())
    }

    func testRejectsMissingExtraAndLinkedEntries() throws {
        let root = try temporaryDirectory()
        let files = FileManager.default
        let url = root.appendingPathComponent("bad.capture")
        try files.copyItem(at: fixture("arrow"), to: url)
        let extra = url.appendingPathComponent("preview.png")
        try Data().write(to: extra)
        XCTAssertThrowsError(try CapturePackage(reading: url))
        try files.removeItem(at: extra)
        let source = url.appendingPathComponent("source.png")
        try files.removeItem(at: source)
        XCTAssertThrowsError(try CapturePackage(reading: url))
        try files.createSymbolicLink(at: source, withDestinationURL: fixture("arrow").appendingPathComponent("source.png"))
        XCTAssertThrowsError(try CapturePackage(reading: url))
        let link = root.appendingPathComponent("link.capture")
        try files.createSymbolicLink(at: link, withDestinationURL: fixture("arrow"))
        XCTAssertThrowsError(try CapturePackage(reading: link))
    }

    func testRGBAWithSplitChunksAndValidChecksums() throws {
        // Minimal zlib fixtures. All have valid CRCs, even those with invalid raster data.
        let pixel = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAA0lEQVR4nGOqZ4K+AAAACElEQVRgAAIAAAUAAQKnrkoAAAAASUVORK5CYII="
        let package = try CapturePackage(document: .init(), sourcePNG: XCTUnwrap(Data(base64Encoded: pixel)))
        XCTAssertEqual(package.width, 1)
        XCTAssertEqual(package.height, 1)
        let invalidFilter = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAA0lEQVR4nGOqZ4K+AAAACElEQVRlAAIAAB4ABsRQeRwAAAAASUVORK5CYII="
        let wide = "iVBORw0KGgoAAAANSUhEUgAAQAEAAAABCAYAAADJXd1mAAAAA0lEQVR4nGOqZ4K+AAAABklEQVQAAAABAAFGM0NhAAAAAElFTkSuQmCC"
        let excessData = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAA0lEQVR4nGOqZ4K+AAAACElEQVRgAAEAAAYAAYZ1Yr0AAAAASUVORK5CYII="
        for fixture in [invalidFilter, wide, excessData] {
            let data = try XCTUnwrap(Data(base64Encoded: fixture))
            XCTAssertThrowsError(try CapturePackage(document: .init(), sourcePNG: data))
        }
    }

    func testRejectsDamagedOrOversizedAssets() throws {
        let png = try Data(contentsOf: fixture("arrow").appendingPathComponent("source.png"))
        var badCRC = png
        badCRC[48] ^= 1
        for data in [Data(), Data(png.prefix(12)), Data(png.dropLast()), png + Data([0]), badCRC] {
            XCTAssertThrowsError(try CapturePackage(document: .init(), sourcePNG: data))
        }
        XCTAssertThrowsError(try CaptureDocument(json: Data(repeating: 32, count: 8 * 1024 * 1024 + 1)))
        let url = try temporaryDirectory().appendingPathComponent("large.capture")
        try FileManager.default.copyItem(at: fixture("arrow"), to: url)
        let file = try FileHandle(forWritingTo: url.appendingPathComponent("source.png"))
        try file.truncate(atOffset: 128 * 1024 * 1024 + 1)
        try file.close()
        XCTAssertThrowsError(try CapturePackage(reading: url)) {
            XCTAssertEqual($0 as? CaptureDocumentError, .tooLarge("source.png"))
        }
    }
}
