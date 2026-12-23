import Foundation

public enum CaptureDocumentError: Error, Equatable {
    case unsupportedVersion(Int)
    case invalidManifest(String)
    case invalidPackage
    case invalidPNG
    case tooLarge(String)
}

/// The v1 manifest, independent of view coordinates and live editor state.
public struct CaptureDocument: Equatable {
    public struct Point: Codable, Equatable {
        public var x, y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }

        fileprivate var valid: Bool {
            (-32768...32768).contains(x) && (-32768...32768).contains(y)
        }
    }

    public struct Bounds: Codable, Equatable {
        public var x, y, width, height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        fileprivate var valid: Bool {
            Point(x: x, y: y).valid && (0.01...32768).contains(width) && (0.01...32768).contains(height)
        }
    }

    public struct Mark: Equatable {
        public enum Shape: Equatable {
            case arrow(start: Point, end: Point, strokeWidth: Double)
            case rectangle(bounds: Bounds, strokeWidth: Double)
            case ellipse(bounds: Bounds, strokeWidth: Double)
            case highlight(points: [Point], strokeWidth: Double)
            case text(bounds: Bounds, text: String, fontSize: Double, background: String)
        }

        public let id: UUID
        public var color: String
        public var shape: Shape

        public init(id: UUID = UUID(), color: String, shape: Shape) {
            self.id = id
            self.color = color
            self.shape = shape
        }

        private func isColor(_ value: String) -> Bool {
            value.utf8.count == 9 && value.first == "#" && value.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit }
        }

        fileprivate var valid: Bool {
            guard isColor(color) else { return false }
            let widths = 0.1...512.0
            switch shape {
            case let .arrow(start, end, width):
                return start.valid && end.valid && start != end && widths.contains(width)
            case let .rectangle(box, width), let .ellipse(box, width):
                return box.valid && widths.contains(width)
            case let .highlight(points, width):
                return (2...65536).contains(points.count) && points.allSatisfy(\.valid) && widths.contains(width)
            case let .text(box, text, size, background):
                return box.valid && (1...16384).contains(text.unicodeScalars.count)
                    && (1...512).contains(size) && isColor(background)
            }
        }
    }

    public var annotations: [Mark]

    public init(annotations: [Mark] = []) {
        self.annotations = annotations
    }

    public func validate() throws {
        guard annotations.count <= 4096 else { throw CaptureDocumentError.tooLarge("annotations") }
        var ids = Set<UUID>()
        for mark in annotations {
            guard ids.insert(mark.id).inserted else {
                throw CaptureDocumentError.invalidManifest("Duplicate ID \(mark.id)")
            }
            guard mark.valid else { throw CaptureDocumentError.invalidManifest("Invalid mark \(mark.id)") }
        }
    }

    static let manifestLimit = 8 * 1024 * 1024

    private struct Header: Decodable { let version: Int }
    private struct V1: Codable {
        let version: Int
        let annotations: [Mark]
    }

    public init(json: Data) throws {
        guard json.count <= Self.manifestLimit else { throw CaptureDocumentError.tooLarge("document.json") }
        guard !json.starts(with: [0xef, 0xbb, 0xbf]), !json.contains(0),
              String(data: json, encoding: .utf8) != nil else {
            throw CaptureDocumentError.invalidManifest("Expected UTF-8 without a BOM")
        }
        let decoder = JSONDecoder()
        let version = try decoder.decode(Header.self, from: json).version
        guard version == 1 else { throw CaptureDocumentError.unsupportedVersion(version) }
        let manifest = try decoder.decode(V1.self, from: json)
        self.init(annotations: manifest.annotations)
        try validate()
        try checkFields(json)
    }

    public func json() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let data = try encoder.encode(V1(version: 1, annotations: annotations))
        guard data.count <= Self.manifestLimit else { throw CaptureDocumentError.tooLarge("document.json") }
        return data
    }

    // Codable ignores extra keys. Every v1 field is required, so any additional
    // key (including a duplicate) increases the total number of member separators.
    private func checkFields(_ data: Data) throws {
        var expected = 2 // version and annotations
        for mark in annotations {
            expected += 3 // id, color and type
            switch mark.shape {
            case .arrow: expected += 3 + 2 * 2
            case .rectangle, .ellipse: expected += 2 + 4
            case .highlight(let points, _): expected += 2 + 2 * points.count
            case .text: expected += 4 + 4
            }
        }
        var quoted = false
        var escaped = false
        for byte in data {
            if escaped { escaped = false }
            else if quoted && byte == 92 { escaped = true }
            else if byte == 34 { quoted.toggle() }
            else if !quoted && byte == 58 { expected -= 1 }
        }
        guard expected == 0 else { throw CaptureDocumentError.invalidManifest("Unknown or duplicate field") }
    }
}

extension CaptureDocument.Mark: Codable {
    private enum Key: String, CodingKey {
        case id, type, color, start, end, bounds, points, strokeWidth, text, fontSize, background
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        id = try values.decode(UUID.self, forKey: .id)
        color = try values.decode(String.self, forKey: .color)
        func width() throws -> Double { try values.decode(Double.self, forKey: .strokeWidth) }
        func bounds() throws -> CaptureDocument.Bounds { try values.decode(CaptureDocument.Bounds.self, forKey: .bounds) }
        let type = try values.decode(String.self, forKey: .type)
        switch type {
        case "arrow":
            shape = try .arrow(start: values.decode(CaptureDocument.Point.self, forKey: .start),
                               end: values.decode(CaptureDocument.Point.self, forKey: .end), strokeWidth: width())
        case "rectangle": shape = try .rectangle(bounds: bounds(), strokeWidth: width())
        case "ellipse": shape = try .ellipse(bounds: bounds(), strokeWidth: width())
        case "highlight":
            shape = try .highlight(points: values.decode([CaptureDocument.Point].self, forKey: .points), strokeWidth: width())
        case "text":
            shape = try .text(bounds: bounds(), text: values.decode(String.self, forKey: .text),
                              fontSize: values.decode(Double.self, forKey: .fontSize),
                              background: values.decode(String.self, forKey: .background))
        default: throw CaptureDocumentError.invalidManifest("Unknown annotation type \(type)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(id, forKey: .id)
        try values.encode(color, forKey: .color)
        switch shape {
        case let .arrow(start, end, width):
            try values.encode("arrow", forKey: .type)
            try values.encode(start, forKey: .start)
            try values.encode(end, forKey: .end)
            try values.encode(width, forKey: .strokeWidth)
        case let .rectangle(box, width):
            try values.encode("rectangle", forKey: .type)
            try values.encode(box, forKey: .bounds)
            try values.encode(width, forKey: .strokeWidth)
        case let .ellipse(box, width):
            try values.encode("ellipse", forKey: .type)
            try values.encode(box, forKey: .bounds)
            try values.encode(width, forKey: .strokeWidth)
        case let .highlight(points, width):
            try values.encode("highlight", forKey: .type)
            try values.encode(points, forKey: .points)
            try values.encode(width, forKey: .strokeWidth)
        case let .text(box, text, size, background):
            try values.encode("text", forKey: .type)
            try values.encode(box, forKey: .bounds)
            try values.encode(text, forKey: .text)
            try values.encode(size, forKey: .fontSize)
            try values.encode(background, forKey: .background)
        }
    }
}
