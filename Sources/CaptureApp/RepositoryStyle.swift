import AppKit
import CaptureCore

/// Creation defaults only. Saved marks and renderers never consult the repository.
struct RepositoryStyle {
    struct Defaults {
        var color: NSColor?
        var size: CGFloat?
        var background: NSColor?
    }

    static let filename = ".capture-style.json"
    private var tools: [Tool: Defaults] = [:]
    private(set) var invalid = false
    subscript(_ tool: Tool) -> Defaults { tools[tool] ?? Defaults() }

    init(for document: URL? = nil) {
        guard let document, document.isFileURL else { return }
        var directory = document.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        while true {
            let file = directory.appendingPathComponent(Self.filename)
            if FileManager.default.fileExists(atPath: file.path) {
                do {
                    let fd = Darwin.open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
                    guard fd >= 0 else { throw Failure.invalid }
                    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                    defer { try? handle.close() }
                    var info = stat()
                    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                          let data = try handle.read(upToCount: 65537), data.count <= 65536 else { throw Failure.invalid }
                    tools = try Self.parse(data)
                } catch { invalid = true }
                return
            }
            if directory.path == "/" || FileManager.default.fileExists(atPath: directory.appendingPathComponent(".git").path) { return }
            directory.deleteLastPathComponent()
        }
    }

    private enum Failure: Error { case invalid }

    private static func parse(_ data: Data) throws -> [Tool: Defaults] {
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = object.removeValue(forKey: "version") as? NSNumber,
              CFGetTypeID(version) != CFBooleanGetTypeID(), version == 1 else { throw Failure.invalid }
        var result = [Tool: Defaults]()
        for (name, raw) in object {
            guard let tool = Tool(rawValue: name), var fields = raw as? [String: Any] else { throw Failure.invalid }
            var style = Defaults()
            let key: String
            let range: ClosedRange<Double>
            switch tool {
            case .arrow, .rectangle, .ellipse, .highlighter:
                key = "strokeWidth"
                range = 1...256
            case .step:
                key = "diameter"
                range = 12...512
            case .text:
                key = "fontSize"
                range = 6...256
                style.background = try fields.removeValue(forKey: "backgroundColor").map(color)
            default: throw Failure.invalid
            }
            style.color = try fields.removeValue(forKey: "color").map(color)
            if let rawSize = fields.removeValue(forKey: key) {
                guard let number = rawSize as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                      range.contains(number.doubleValue) else { throw Failure.invalid }
                style.size = CGFloat(number.doubleValue)
            }
            guard fields.isEmpty else { throw Failure.invalid }
            result[tool] = style
        }
        return result
    }

    private static func color(_ raw: Any) throws -> NSColor {
        guard let value = raw as? String, value.first == "#", [7, 9].contains(value.count),
              value.dropFirst().allSatisfy({ $0.isHexDigit }),
              let hex = UInt32(value.dropFirst(), radix: 16) else { throw Failure.invalid }
        let rgba = value.count == 7 ? hex << 8 | 255 : hex
        func component(_ shift: Int) -> CGFloat { CGFloat((rgba >> shift) & 255) / 255 }
        return NSColor(srgbRed: component(24), green: component(16), blue: component(8), alpha: component(0))
    }
}
