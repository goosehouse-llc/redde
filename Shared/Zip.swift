import Compression
import Foundation

/// Just enough of a zip reader for a ChatGPT export or a design someone attaches: the central
/// directory, and stored or deflated files (Compression's ZLIB is raw deflate). No zip64; an
/// encrypted file is marked, not read.
nonisolated struct Zip {
    enum Failure: Error, Equatable { case unreadable, tooLarge }

    struct Entry: Equatable {
        var name: String
        var method: UInt16
        /// Locked with a password: its bytes can't be read.
        var encrypted = false
        var compressedSize: Int
        var size: Int
        var localOffset: Int
    }

    let data: Data
    let entries: [Entry]

    init(_ data: Data) throws {
        self.data = data
        // The end of central directory record: its signature within the last 64 KB + 22 bytes.
        let tail = max(0, data.count - 65_557)
        guard let end = (tail..<max(tail, data.count - 21)).reversed().first(where: { Zip.u32(data, $0) == 0x0605_4B50 }) else {
            throw Failure.unreadable
        }
        let count = Int(Zip.u16(data, end + 10))
        var offset = Int(Zip.u32(data, end + 16))
        guard offset != 0xFFFF_FFFF else { throw Failure.tooLarge }
        var entries: [Entry] = []
        for _ in 0..<count {
            guard offset + 46 <= data.count, Zip.u32(data, offset) == 0x0201_4B50 else { throw Failure.unreadable }
            let flags = Zip.u16(data, offset + 8), method = Zip.u16(data, offset + 10)
            let compressed = Int(Zip.u32(data, offset + 20)), size = Int(Zip.u32(data, offset + 24))
            let nameLength = Int(Zip.u16(data, offset + 28)), extra = Int(Zip.u16(data, offset + 30)), comment = Int(Zip.u16(data, offset + 32))
            let local = Int(Zip.u32(data, offset + 42))
            guard offset + 46 + nameLength <= data.count else { throw Failure.unreadable }
            let name = String(decoding: data[(data.startIndex + offset + 46)..<(data.startIndex + offset + 46 + nameLength)], as: UTF8.self)
            entries.append(Entry(name: name, method: method, encrypted: flags & 1 != 0, compressedSize: compressed, size: size, localOffset: local))
            offset += 46 + nameLength + extra + comment
        }
        self.entries = entries
    }

    func contents(of entry: Entry, limit: Int) throws -> Data {
        guard entry.size <= limit, entry.compressedSize != 0xFFFF_FFFF else { throw Failure.tooLarge }
        guard !entry.encrypted else { throw Failure.unreadable }
        let local = entry.localOffset
        guard local + 30 <= data.count, Zip.u32(data, local) == 0x0403_4B50 else { throw Failure.unreadable }
        let start = local + 30 + Int(Zip.u16(data, local + 26)) + Int(Zip.u16(data, local + 28))
        guard start + entry.compressedSize <= data.count else { throw Failure.unreadable }
        let packed = data[(data.startIndex + start)..<(data.startIndex + start + entry.compressedSize)]
        switch entry.method {
        case 0: return Data(packed)
        case 8: return try Zip.inflate(Data(packed), size: entry.size)
        default: throw Failure.unreadable
        }
    }

    static func inflate(_ packed: Data, size: Int) throws -> Data {
        guard size > 0 else { return Data() }
        var out = Data(count: size)
        let written = out.withUnsafeMutableBytes { (target: UnsafeMutableRawBufferPointer) -> Int in
            packed.withUnsafeBytes { (source: UnsafeRawBufferPointer) -> Int in
                compression_decode_buffer(target.bindMemory(to: UInt8.self).baseAddress!, size,
                                          source.bindMemory(to: UInt8.self).baseAddress!, packed.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw Failure.unreadable }
        return out
    }

    static func u16(_ data: Data, _ at: Int) -> UInt16 {
        guard at + 2 <= data.count else { return 0 }
        let i = data.startIndex + at
        return UInt16(data[i]) | UInt16(data[i + 1]) << 8
    }

    static func u32(_ data: Data, _ at: Int) -> UInt32 {
        guard at + 4 <= data.count else { return 0 }
        let i = data.startIndex + at
        return UInt32(data[i]) | UInt32(data[i + 1]) << 8 | UInt32(data[i + 2]) << 16 | UInt32(data[i + 3]) << 24
    }
}
