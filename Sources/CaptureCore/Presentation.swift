import AppKit

/// Output-only framing. The canvas, including marks beyond the image, stays at its chosen pixel scale.
public struct Presentation {
    public enum Layout: Int { case fit, wide, square }
    public enum Background: Int { case matched, light, dark }

    public let size: CGSize
    public let content: CGRect
    private let bounds: CGRect
    private let background: Background

    public init(bounds: CGRect, layout: Layout = .fit, background: Background = .matched,
                retina: Bool = false) throws {
        try EditableDocument.checkSize(bounds.size)
        self.bounds = bounds
        self.background = background
        let padding = max(12, ceil(min(bounds.width, bounds.height) * 0.10))
        let padded = CGSize(width: bounds.width + 2 * padding, height: bounds.height + 2 * padding)
        let frame: CGSize
        switch layout {
        case .fit: frame = padded
        case .wide:
            let unit = ceil(max(padded.width / 16, padded.height / 9))
            frame = CGSize(width: 16 * unit, height: 9 * unit)
        case .square:
            let side = max(padded.width, padded.height)
            frame = CGSize(width: side, height: side)
        }
        let scale: CGFloat = retina ? 2 : 1
        size = CGSize(width: frame.width * scale, height: frame.height * scale)
        try EditableDocument.checkSize(size)
        content = CGRect(x: floor((frame.width - bounds.width) / 2) * scale,
                         y: floor((frame.height - bounds.height) / 2) * scale,
                         width: bounds.width * scale, height: bounds.height * scale)
    }

    public func render(_ state: AnnotationDocumentState, preview: Bool = false) throws -> CGImage {
        let scale = preview ? min(1, 1200 / max(size.width, size.height)) : 1
        let pixels = CGSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
        let drawing = CGSize(width: max(1, (content.width * scale).rounded()), height: max(1, (content.height * scale).rounded()))
        guard let base = state.baseCGImage, (state.cropRect ?? state.canvasBounds) == bounds,
              let image = ImageRenderer.composite(base, size: state.imageSize, annotations: state.annotations,
                                                   crop: bounds, outputSize: drawing),
              let context = CGContext(data: nil, width: Int(pixels.width), height: Int(pixels.height),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw EditableError.unsupported }
        context.scaleBy(x: pixels.width / size.width, y: pixels.height / size.height)
        let frame = CGRect(origin: .zero, size: size)
        let average = ImageRenderer.averageVisibleColor(in: base)
        switch background {
        case .light: context.setFillColor(red: 0.94, green: 0.96, blue: 0.99, alpha: 1)
        case .dark: context.setFillColor(red: 0.10, green: 0.14, blue: 0.22, alpha: 1)
        case .matched:
            context.setFillColor(average)
            context.fill(frame)
            context.setFillColor(red: 0.63, green: 0.72, blue: 0.86, alpha: 0.32)
        }
        context.fill(frame)
        let short = min(content.width, content.height)
        let corner = short * 0.028
        let path = CGPath(roundedRect: content, cornerWidth: corner, cornerHeight: corner, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -short * 0.018), blur: short * 0.044,
                          color: CGColor(gray: 0, alpha: 0.29))
        context.setFillColor(average)
        context.addPath(path)
        context.fillPath()
        context.restoreGState()
        context.addPath(path)
        context.clip()
        context.interpolationQuality = .high
        context.draw(image, in: content)
        guard let result = context.makeImage() else { throw EditableError.unsupported }
        return result
    }

    public func png(_ state: AnnotationDocumentState) throws -> Data {
        guard let data = NSBitmapImageRep(cgImage: try render(state)).representation(using: .png, properties: [:])
        else { throw EditableError.unsupported }
        return data
    }
}
