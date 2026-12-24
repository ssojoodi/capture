import AppKit
import Darwin
import ImageIO

public enum EditableError: LocalizedError {
    case changed, unsupported, size
    public var errorDescription: String? {
        switch self {
        case .changed: return "This document changed on disk. Reopen it or save a new copy."
        case .unsupported: return "Could not represent this image or annotation in Capture v1."
        case .size: return "The image exceeds 16,384 pixels per side or 32 megapixels."
        }
    }
}

/// Tracks the source pixels and the last successfully read or written package.
public final class EditableDocument {
    public let url: URL
    private var baseline: CapturePackage
    private var original: CGImage?

    private init(url: URL, package: CapturePackage, original: CGImage?) {
        self.url = url
        baseline = package
        self.original = original
    }

    public static func open(_ url: URL, in state: AnnotationDocumentState) throws -> EditableDocument {
        let content = try Content(url)
        state.load(image: NSImage(cgImage: content.image, size: content.size))
        state.annotations = content.marks
        return EditableDocument(url: url, package: content.package, original: state.baseCGImage)
    }

    struct Content {
        let package: CapturePackage
        let image: CGImage
        let marks: [Annotation]
        let size: CGSize
        let canvas: CGRect

        init(_ url: URL) throws {
            package = try CapturePackage(reading: url)
            guard let source = CGImageSourceCreateWithData(package.sourcePNG as CFData, nil),
                  let cg = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  cg.width == package.width, cg.height == package.height else { throw EditableError.unsupported }
            image = cg
            size = CGSize(width: cg.width, height: cg.height)
            marks = package.document.annotations.map { $0.annotation(height: CGFloat(cg.height)) }
            canvas = marks.reduce(CGRect(origin: .zero, size: size)) { $0.union($1.renderedBounds) }.integral
            try EditableDocument.checkSize(canvas.size)
        }
    }

    /// NSImage snapshots can register an application even without an NSApplication instance.
    /// Keep both ends of the command-line pipeline in ImageIO.
    public static func renderPNG(_ url: URL) throws -> Data {
        let content = try Content(url)
        guard let image = ImageRenderer.composite(content.image, size: content.size, annotations: content.marks,
                                                  crop: content.canvas, outputSize: content.canvas.size) else {
            throw EditableError.unsupported
        }
        return try image.encodedPNG()
    }

    public static func create(_ url: URL, from state: AnnotationDocumentState) throws -> EditableDocument {
        let package = try state.package()
        try package.write(to: url)
        return EditableDocument(url: url, package: package, original: state.baseCGImage)
    }

    public func save(_ state: AnnotationDocumentState) throws {
        let package = try state.package(reusing: original === state.baseCGImage ? baseline.sourcePNG : nil)
        let staged = url.deletingLastPathComponent().appendingPathComponent(".\(UUID()).capture")
        try package.write(to: staged)
        defer { try? FileManager.default.removeItem(at: staged) }
        // Serialize Capture writers across the read/compare/swap, including across processes.
        let parent = Darwin.open(url.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY)
        guard parent >= 0 else { throw EditableError.changed }
        defer { close(parent) }
        guard flock(parent, LOCK_EX | LOCK_NB) == 0,
              try CapturePackage(reading: url) == baseline else { throw EditableError.changed }
        guard renamex_np(staged.path, url.path, UInt32(RENAME_SWAP)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        baseline = package
        original = state.baseCGImage
    }
}

extension EditableDocument {
    static func checkSize(_ size: CGSize) throws {
        guard size.width > 0, size.height > 0, size.width <= 16384, size.height <= 16384,
              size.width * size.height <= 32_000_000 else { throw EditableError.size }
    }

}

extension AnnotationDocumentState {
    fileprivate func package(reusing bytes: Data? = nil) throws -> CapturePackage {
        try EditableDocument.checkSize(canvasBounds.size)
        guard let baseCGImage else { throw EditableError.unsupported }
        return try CapturePackage(image: baseCGImage, annotations: annotations, reusing: bytes)
    }
}

extension CapturePackage {
    init(image: CGImage, annotations: [Annotation], reusing bytes: Data? = nil) throws {
        let marks = try annotations.map { try CaptureDocument.Mark($0, height: CGFloat(image.height)) }
        try self.init(document: .init(annotations: marks), sourcePNG: bytes ?? image.packagePNG())
    }
}

private extension CGImage {
    func encodedPNG() throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            throw EditableError.unsupported
        }
        CGImageDestinationAddImage(destination, self, nil)
        guard CGImageDestinationFinalize(destination) else { throw EditableError.unsupported }
        return data as Data
    }

    func packagePNG() throws -> Data {
        guard width <= 16384, height <= 16384, width * height <= 32_000_000 else { throw EditableError.size }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw EditableError.unsupported }
        context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { throw EditableError.unsupported }
        let png = try image.encodedPNG()
        // Keep only the three chunk types in the v1 profile.
        var result = Data(png.prefix(8))
        var offset = 8
        while offset + 12 <= png.count {
            let length = png[offset..<offset+4].reduce(0) { $0 * 256 + Int($1) }
            let end = offset + 12 + length
            guard end <= png.count else { throw EditableError.unsupported }
            if ["IHDR", "IDAT", "IEND"].contains(String(decoding: png[offset+4..<offset+8], as: UTF8.self)) {
                result.append(png[offset..<end])
            }
            offset = end
        }
        return result
    }
}

private extension NSColor {
    var rgba: String {
        let c = usingColorSpace(.sRGB) ?? self
        return "#" + [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map {
            String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded()))
        }.joined()
    }

    convenience init(rgba: String) {
        let value = UInt32(rgba.dropFirst(), radix: 16)!
        func component(_ shift: Int) -> CGFloat { CGFloat((value >> shift) & 255) / 255 }
        self.init(srgbRed: component(24), green: component(16), blue: component(8), alpha: component(0))
    }
}

private extension CaptureDocument.Mark {
    init(_ annotation: Annotation, height: CGFloat) throws {
        func point(_ p: CGPoint) -> CaptureDocument.Point { .init(x: p.x, y: height - p.y) }
        let r = annotation.bounds
        let box = CaptureDocument.Bounds(x: r.minX, y: height - r.maxY, width: r.width, height: r.height)
        switch annotation {
        case let a as StepAnnotation:
            self.init(id: a.id, color: a.color.rgba, shape: .step(center: point(a.center), number: a.number, diameter: a.diameter))
        case let a as ArrowAnnotation:
            self.init(id: a.id, color: a.color.rgba, shape: .arrow(start: point(a.start), end: point(a.end), strokeWidth: a.strokeWidth))
        case let a as RectangleAnnotation:
            self.init(id: a.id, color: a.strokeColor.rgba, shape: .rectangle(bounds: box, strokeWidth: a.strokeWidth))
        case let a as EllipseAnnotation:
            self.init(id: a.id, color: a.strokeColor.rgba, shape: .ellipse(bounds: box, strokeWidth: a.strokeWidth))
        case let a as HighlightAnnotation:
            self.init(id: a.id, color: a.color.rgba, shape: .highlight(points: a.points.map(point), strokeWidth: a.strokeWidth))
        case let a as TextAnnotation:
            self.init(id: a.id, color: a.textColor.rgba, shape: .text(bounds: box, text: a.text, fontSize: a.fontSize,
                background: a.drawsBackground ? a.backgroundColor.rgba : "#00000000"))
        default: throw EditableError.unsupported
        }
    }

    func annotation(height: CGFloat) -> Annotation {
        func point(_ p: CaptureDocument.Point) -> CGPoint { CGPoint(x: p.x, y: height - p.y) }
        func rect(_ r: CaptureDocument.Bounds) -> CGRect {
            CGRect(x: r.x, y: height - r.y - r.height, width: r.width, height: r.height)
        }
        let c = NSColor(rgba: color)
        switch shape {
        case let .step(center, number, diameter):
            return StepAnnotation(id: id, center: point(center), number: number, diameter: diameter, color: c)
        case let .arrow(start, end, width):
            return ArrowAnnotation(id: id, start: point(start), end: point(end), color: c, strokeWidth: width)
        case let .rectangle(box, width):
            return RectangleAnnotation(id: id, bounds: rect(box), strokeColor: c, strokeWidth: width)
        case let .ellipse(box, width):
            return EllipseAnnotation(id: id, bounds: rect(box), strokeColor: c, strokeWidth: width)
        case let .highlight(points, width):
            return HighlightAnnotation(id: id, points: points.map(point), color: c, strokeWidth: width)
        case let .text(box, text, size, background):
            let bg = NSColor(rgba: background)
            return TextAnnotation(id: id, bounds: rect(box), text: text, fontSize: size, textColor: c,
                                  backgroundColor: bg, drawsBackground: bg.alphaComponent > 0)
        }
    }
}
