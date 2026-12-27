import Foundation
#if canImport(CZlib)
import CZlib
#else
import zlib
#endif

/// Reads zip files: backups and Office documents
public struct ZipReader: Sendable {
    public struct Entry: Sendable {
        public var name: String
        var method: Int
        var packed: Int
        public var size: Int
        var offset: Int
        var crc: UInt32
    }

    private let data: Data
    public let entries: [Entry]

    public init(_ url: URL) throws {
        // Mapped, so a large backup is not read into memory
        try self.init(Data(contentsOf: url, options: .alwaysMapped))
    }

    init(_ data: Data) throws {
        self.data = data
        let broken = APIError("This is not a readable zip file")
        // The table of contents is at the end, before a comment of unknown length
        var end = data.count - 22
        while end >= 0, end > data.count - 65_600, data.number(end, 4) != 0x0605_4b50 { end -= 1 }
        guard end >= 0, data.number(end, 4) == 0x0605_4b50 else { throw broken }
        let count = data.number(end + 10, 2)
        var at = data.number(end + 16, 4)
        guard count != 0xFFFF, at != 0xFFFF_FFFF else { throw APIError("Zip files over 4 GB cannot be read") }
        var entries: [Entry] = []
        for _ in 0..<count {
            guard at + 46 <= data.count, data.number(at, 4) == 0x0201_4b50 else { throw broken }
            let name = data.number(at + 28, 2)
            guard at + 46 + name <= data.count else { throw broken }
            entries.append(Entry(
                name: String(decoding: data[(at + 46)..<(at + 46 + name)], as: UTF8.self),
                method: data.number(at + 10, 2), packed: data.number(at + 20, 4), size: data.number(at + 24, 4),
                offset: data.number(at + 42, 4), crc: UInt32(data.number(at + 16, 4))
            ))
            at += 46 + name + data.number(at + 30, 2) + data.number(at + 32, 2)
        }
        self.entries = entries
    }

    public func read(_ name: String) throws -> Data? {
        guard let entry = entries.first(where: { $0.name == name }) else { return nil }
        var result = Data()
        try read(entry) { result.append($0) }
        return result
    }

    public func extract(_ entry: Entry, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try read(entry) { try file.write(contentsOf: $0) }
    }

    private func read(_ entry: Entry, _ output: (Data) throws -> Void) throws {
        let broken = APIError("\(entry.name) in the zip file is damaged")
        guard entry.offset + 30 <= data.count, data.number(entry.offset, 4) == 0x0403_4b50 else { throw broken }
        let start = entry.offset + 30 + data.number(entry.offset + 26, 2) + data.number(entry.offset + 28, 2)
        guard start + entry.packed <= data.count else { throw broken }
        let packed = data[start..<(start + entry.packed)]
        var sum = crc32(0, nil, 0)
        func write(_ part: Data) throws {
            sum = part.withUnsafeBytes { crc32(sum, $0.bindMemory(to: UInt8.self).baseAddress, uInt(part.count)) }
            try output(part)
        }
        switch entry.method {
        case 0: try write(Data(packed))
        case 8: try Self.stream(packed, unpack: true, write)
        default: throw APIError("\(entry.name) uses a compression this app cannot read")
        }
        guard UInt32(truncatingIfNeeded: sum) == entry.crc else { throw broken }
    }

    static func stream(_ input: Data, unpack: Bool, _ output: (Data) throws -> Void) throws {
        var z = z_stream()
        let size = Int32(MemoryLayout<z_stream>.size)
        // Negative window bits: zip entries have no zlib header
        let opened = unpack ? inflateInit2_(&z, -15, ZLIB_VERSION, size)
            : deflateInit2_(&z, 6, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, size)
        guard opened == Z_OK else { throw APIError("Compression failed") }
        defer { _ = unpack ? inflateEnd(&z) : deflateEnd(&z) }
        var buffer = [UInt8](repeating: 0, count: 1 << 18)
        var done = false
        // In pieces, because the counters are 32 bits wide
        var position = input.startIndex
        while !done {
            let next = min(position + (1 << 24), input.endIndex)
            let last = next == input.endIndex
            try input[position..<next].withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                z.next_in = UnsafeMutablePointer(mutating: bytes.bindMemory(to: UInt8.self).baseAddress)
                z.avail_in = uInt(bytes.count)
                repeat {
                    let (code, room) = buffer.withUnsafeMutableBufferPointer { out -> (Int32, Int) in
                        z.next_out = out.baseAddress
                        z.avail_out = uInt(out.count)
                        let flush = last && !unpack ? Z_FINISH : Z_NO_FLUSH
                        return (unpack ? inflate(&z, flush) : deflate(&z, flush), Int(z.avail_out))
                    }
                    let count = buffer.count - room
                    if count > 0 { try output(Data(buffer[..<count])) }
                    if code == Z_STREAM_END { done = true; return }
                    guard code == Z_OK || code == Z_BUF_ERROR else { throw APIError("The compressed data is damaged") }
                    if count == 0 && z.avail_in == 0 { break }
                } while z.avail_in > 0 || z.avail_out == 0
            }
            if !done, last { throw APIError("The compressed data ends too early") }
            position = next
        }
    }
}

public final class ZipWriter {
    private let file: FileHandle
    private var offset = 0
    private var contents = Data()
    private var count = 0

    public init(_ url: URL) throws {
        try Data().write(to: url)
        file = try FileHandle(forWritingTo: url)
    }

    public func add(_ name: String, _ data: Data) throws {
        let bytes = Data(name.utf8)
        // Photos and videos are compressed already
        let suffix = name.split(separator: ".").last?.lowercased() ?? ""
        let stores = ["jpg", "jpeg", "png", "webp", "heic", "mp4", "mov", "m4a", "mp3", "docx", "pptx", "epub"].contains(suffix)
        var sum = crc32(0, nil, 0)
        for start in stride(from: data.startIndex, to: data.endIndex, by: 1 << 24) {
            let part = data[start..<min(start + (1 << 24), data.endIndex)]
            sum = part.withUnsafeBytes { crc32(sum, $0.bindMemory(to: UInt8.self).baseAddress, uInt(part.count)) }
        }
        func header(_ packed: Int) -> Data {
            var h = Data()
            h.add(20, 2); h.add(0x0800, 2); h.add(stores ? 0 : 8, 2); h.add(0, 2); h.add(0x5821, 2)
            h.add(Int(UInt32(truncatingIfNeeded: sum)), 4); h.add(packed, 4); h.add(data.count, 4); h.add(bytes.count, 2)
            return h
        }
        func local(_ packed: Int) -> Data {
            var h = Data()
            h.add(0x0403_4b50, 4)
            h.append(header(packed))
            h.add(0, 2)
            h.append(bytes)
            return h
        }
        let start = offset
        try file.write(contentsOf: local(0))
        var packed = 0
        if stores {
            try file.write(contentsOf: data)
            packed = data.count
        } else {
            try ZipReader.stream(data, unpack: false) {
                try file.write(contentsOf: $0)
                packed += $0.count
            }
        }
        offset = start + 30 + bytes.count + packed
        guard offset < 0xFFFF_FFFF, count < 0xFFFE else { throw APIError("The backup is too large: over 4 GB or 65,000 files") }
        // The packed size is known only now
        try file.seek(toOffset: UInt64(start))
        try file.write(contentsOf: local(packed))
        try file.seek(toOffset: UInt64(offset))
        contents.add(0x0201_4b50, 4)
        contents.add(20, 2)
        contents.append(header(packed))
        for width in [2, 2, 2, 2, 4] { contents.add(0, width) }
        contents.add(start, 4)
        contents.append(bytes)
        count += 1
    }

    public func finish() throws {
        var end = contents
        end.add(0x0605_4b50, 4)
        end.add(0, 4)
        end.add(count, 2)
        end.add(count, 2)
        end.add(contents.count, 4)
        end.add(offset, 4)
        end.add(0, 2)
        try file.write(contentsOf: end)
        try file.close()
    }
}

extension Data {
    /// Little-endian number at a position counted from the start
    fileprivate func number(_ at: Int, _ width: Int) -> Int {
        guard at >= 0, at + width <= count else { return 0 }
        return (0..<width).reduce(0) { $0 | Int(self[startIndex + at + $1]) << (8 * $1) }
    }

    fileprivate mutating func add(_ value: Int, _ width: Int) {
        for i in 0..<width { append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
    }
}
