import Foundation
import Darwin
import zlib

/// A complete, self-contained v1 document. The validated source is immutable.
public struct CapturePackage: Equatable {
    public var document: CaptureDocument
    public let sourcePNG: Data
    public let width: Int
    public let height: Int

    private static let imageLimit = 128 * 1024 * 1024

    public init(document: CaptureDocument, sourcePNG: Data) throws {
        try document.validate()
        guard sourcePNG.count <= Self.imageLimit else { throw CaptureDocumentError.tooLarge("source.png") }
        (width, height) = try Self.validatePNG(sourcePNG)
        self.document = document
        self.sourcePNG = sourcePNG
    }

    public init(reading directory: URL) throws {
        guard directory.isFileURL, directory.pathExtension == "capture" else { throw CaptureDocumentError.invalidPackage }
        let root = open(directory.path, O_DIRECTORY | O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard root >= 0 else { throw CaptureDocumentError.invalidPackage }
        defer { close(root) }
        try Self.checkEntries(root)
        let json = try Self.read("document.json", from: root, limit: CaptureDocument.manifestLimit)
        let manifest = try CaptureDocument(json: json)
        let image = try Self.read("source.png", from: root, limit: Self.imageLimit)
        try self.init(document: manifest, sourcePNG: image)
    }

    /// Publish a new package only when both files are complete. Never replace an existing item.
    public func write(to directory: URL) throws {
        guard directory.isFileURL, directory.pathExtension == "capture" else { throw CaptureDocumentError.invalidPackage }
        let json = try document.json()
        let staging = directory.deletingLastPathComponent().appendingPathComponent(".capture-\(UUID())")
        let files = FileManager.default
        try files.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: staging) }
        try json.write(to: staging.appendingPathComponent("document.json"), options: .withoutOverwriting)
        try sourcePNG.write(to: staging.appendingPathComponent("source.png"), options: .withoutOverwriting)
        guard renamex_np(staging.path, directory.path, UInt32(RENAME_EXCL)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func checkEntries(_ root: Int32) throws {
        let copy = dup(root)
        guard copy >= 0 else { throw CaptureDocumentError.invalidPackage }
        guard let stream = fdopendir(copy) else {
            close(copy)
            throw CaptureDocumentError.invalidPackage
        }
        defer { closedir(stream) }
        var remaining: Set<String> = ["document.json", "source.png"]
        while true {
            errno = 0
            guard let entry = readdir(stream) else { break }
            let name = withUnsafeBytes(of: entry.pointee.d_name) {
                String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self)
            }
            if name == "." || name == ".." { continue }
            guard remaining.remove(name) != nil else { throw CaptureDocumentError.invalidPackage }
        }
        guard errno == 0 && remaining.isEmpty else { throw CaptureDocumentError.invalidPackage }
    }

    private static func read(_ name: String, from root: Int32, limit: Int) throws -> Data {
        let fd = openat(root, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw CaptureDocumentError.invalidPackage }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_nlink == 1 else {
            throw CaptureDocumentError.invalidPackage
        }
        guard info.st_size <= limit else { throw CaptureDocumentError.tooLarge(name) }
        let data = try file.read(upToCount: Int(info.st_size) + 1) ?? Data()
        guard data.count == info.st_size else { throw CaptureDocumentError.invalidPackage }
        return data
    }

    // The v1 PNG subset needs no color profiles, animation, metadata or interlacing.
    // Check dimensions before inflating and cap the result at exactly one raster.
    private static func validatePNG(_ data: Data) throws -> (Int, Int) {
        let invalid = CaptureDocumentError.invalidPNG
        guard data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else { throw invalid }
        return try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            func word(_ index: Int) -> UInt32 {
                UInt32(bigEndian: bytes.loadUnaligned(fromByteOffset: index, as: UInt32.self))
            }
            var offset = 8
            var width = 0, height = 0, stride = 0
            var compressed = Data()
            while bytes.count - offset >= 12 {
                let count = Int(word(offset))
                guard count <= bytes.count - offset - 12 else { throw invalid }
                let start = offset + 8
                let end = start + count
                let crc = crc32(0, bytes.baseAddress!.advanced(by: offset + 4).assumingMemoryBound(to: UInt8.self), UInt32(count + 4))
                guard crc == word(end) else { throw invalid }
                switch word(offset + 4) {
                case 0x49484452: // IHDR
                    guard offset == 8, count == 13 else { throw invalid }
                    width = Int(word(start))
                    height = Int(word(start + 4))
                    let color = bytes[start + 9]
                    guard (1...16384).contains(width), (1...16384).contains(height),
                          width * height <= 32_000_000, bytes[start + 8] == 8, color == 2 || color == 6,
                          bytes[(start + 10)..<end].allSatisfy({ $0 == 0 }) else { throw invalid }
                    stride = 1 + width * (color == 2 ? 3 : 4)
                case 0x49444154: // IDAT
                    guard width > 0 else { throw invalid }
                    compressed.append(contentsOf: bytes[start..<end])
                case 0x49454E44: // IEND
                    guard count == 0, end + 4 == bytes.count, !compressed.isEmpty else { throw invalid }
                    var length = stride * height
                    var input = compressed.count
                    var raster = [UInt8](repeating: 0, count: length)
                    let status = compressed.withUnsafeBytes {
                        uncompress2(&raster, &length, $0.bindMemory(to: UInt8.self).baseAddress, &input)
                    }
                    guard status == Z_OK, input == compressed.count, length == raster.count else { throw invalid }
                    for row in 0..<height where raster[row * stride] > 4 { throw invalid }
                    return (width, height)
                default: throw invalid
                }
                offset = end + 4
            }
            throw invalid
        }
    }
}
