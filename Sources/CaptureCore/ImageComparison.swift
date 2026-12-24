import AppKit

/// A comparison uses a single raster base with ordinary, independently editable marks.
public struct ImageComparison {
    public struct Input {
        let image: CGImage
        let marks: [Annotation]
        let bounds: CGRect

        public init(image: CGImage, annotations: [Annotation] = []) throws {
            self.image = image
            marks = annotations
            let source = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            bounds = annotations.reduce(source) { $0.union($1.renderedBounds) }.integral
            try EditableDocument.checkSize(bounds.size)
        }

        public init(packageAt url: URL) throws {
            let content = try EditableDocument.Content(url)
            try self.init(image: content.image, annotations: content.marks)
        }

        public init(state: AnnotationDocumentState) throws {
            guard let image = state.baseCGImage else { throw EditableError.unsupported }
            try self.init(image: image, annotations: state.annotations)
        }
    }

    private let image: CGImage
    private let marks: [Annotation]

    public init(before: Input, after: Input) throws {
        let sides = [before, after]
        guard before.marks.count + after.marks.count + 2 <= 4096 else {
            throw CaptureDocumentError.tooLarge("annotations")
        }
        // Size labels for the smaller panel. Keep source pixels at 1:1 even for unequal inputs.
        let font = min(64, max(18, (min(before.bounds.width, after.bounds.width) / 28).rounded()))
        let gap = ceil(font * 0.75)
        let header = 2 * font
        let widths = sides.map { max($0.bounds.width, font * 6) }
        let topOverflow = sides.map { $0.bounds.maxY - CGFloat($0.image.height) }.max()!
        let belowTop = sides.map { CGFloat($0.image.height) - $0.bounds.minY }.max()!
        let size = CGSize(width: widths[0] + widths[1] + 3 * gap,
                          height: gap + belowTop + topOverflow + header + gap)
        try EditableDocument.checkSize(size)
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw EditableError.unsupported }
        context.setFillColor(red: 0.952, green: 0.961, blue: 0.976, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        var placed = [Annotation]()
        var used = Set<UUID>()
        var x = gap
        for (index, side) in sides.enumerated() {
            let width = widths[index]
            let offset = CGPoint(x: x + floor((width - side.bounds.width) / 2) - side.bounds.minX,
                                 y: gap + belowTop - CGFloat(side.image.height))
            let rect = CGRect(origin: offset, size: CGSize(width: side.image.width, height: side.image.height))
            context.draw(side.image, in: rect)
            for mark in side.marks {
                // Two revisions of the same package often share IDs.
                let id = used.contains(mark.id) ? UUID() : mark.id
                used.insert(id)
                let copy = mark.copyAnnotation(id: id)
                copy.moveBy(dx: offset.x, dy: offset.y)
                placed.append(copy)
            }
            let label = TextAnnotation(
                bounds: CGRect(x: x, y: size.height - header - gap / 2, width: width, height: header),
                text: index == 0 ? "Before" : "After", fontSize: font,
                textColor: NSColor(srgbRed: 0.10, green: 0.17, blue: 0.27, alpha: 1),
                backgroundColor: .clear, drawsBackground: false)
            placed.append(label)
            x += width + gap
        }
        guard let output = context.makeImage() else { throw EditableError.unsupported }
        image = output
        marks = placed
    }

    public func makeState() -> AnnotationDocumentState {
        let state = AnnotationDocumentState()
        state.load(image: NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height)))
        state.annotations = marks.map { $0.copyAnnotation() }
        return state
    }

    public func write(to url: URL) throws {
        try CapturePackage(image: image, annotations: marks).write(to: url)
    }
}
