import Compression
import Foundation

/// Writes a PNG with a palette. macOS cannot: CoreGraphics makes no palette image with transparency.
///
/// The format is in the PNG specification, w3.org/TR/png-3. Parts used: IHDR, iCCP or sRGB, PLTE, tRNS, IDAT and IEND.
public enum PNGWriter {
    public enum Failure: Error { case tooLarge, compression }

    /// `palette` is premultiplied, as `Quantizer` makes it. `profile` is an ICC profile, or nil for sRGB.
    public static func write(width: Int, height: Int, palette: [RGBA], indices: [UInt8], profile: Data?) throws -> Data {
        guard width > 0, height > 0, width <= Int(Int32.max), height <= Int(Int32.max), !palette.isEmpty, palette.count <= 256 else {
            throw Failure.tooLarge
        }
        let (count, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow, indices.count == count, indices.allSatisfy({ Int($0) < palette.count }) else { throw Failure.tooLarge }

        // Colors with transparency come first, so the list of alphas ends early.
        let order = palette.indices.sorted { (palette[$0].a == 255 ? 1 : 0, $0) < (palette[$1].a == 255 ? 1 : 0, $1) }
        var newIndex = [UInt8](repeating: 0, count: palette.count)
        for (new, old) in order.enumerated() { newIndex[old] = UInt8(new) }
        let colors = order.map { unpremultiplied(palette[$0]) }

        let depth = palette.count <= 2 ? 1 : palette.count <= 4 ? 2 : palette.count <= 16 ? 4 : 8
        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        var header = Data()
        header.appendBigEndian(UInt32(width))
        header.appendBigEndian(UInt32(height))
        // Bit depth, color type 3 (palette), compression, filter and interlace methods 0.
        header.append(contentsOf: [UInt8(depth), 3, 0, 0, 0])
        try png.appendChunk("IHDR", header)
        if let profile {
            try png.appendChunk("iCCP", Data("ICC profile".utf8) + [0, 0] + zlib(profile))
        } else {
            // Rendering intent: perceptual.
            try png.appendChunk("sRGB", Data([0]))
        }
        try png.appendChunk("PLTE", Data(colors.flatMap { [$0.r, $0.g, $0.b] }))
        let alphas = colors.prefix { $0.a < 255 }.map(\.a)
        if !alphas.isEmpty { try png.appendChunk("tRNS", Data(alphas)) }
        try png.appendChunk("IDAT", zlib(rows(width: width, height: height, depth: depth, indices: indices, newIndex: newIndex)))
        try png.appendChunk("IEND", Data())
        return png
    }

    /// The stored color, without alpha multiplied in. Fully transparent is black.
    static func unpremultiplied(_ c: RGBA) -> RGBA {
        guard c.a > 0 else { return RGBA(0, 0, 0, 0) }
        func channel(_ value: UInt8) -> UInt8 { UInt8(min(255, (Int(value) * 255 + Int(c.a) / 2) / Int(c.a))) }
        return RGBA(channel(c.r), channel(c.g), channel(c.b), c.a)
    }

    /// Each row begins with filter type 0. With a palette that packs best: neighboring indices say nothing about each other.
    static func rows(width: Int, height: Int, depth: Int, indices: [UInt8], newIndex: [UInt8]) -> Data {
        let perByte = 8 / depth
        let rowBytes = (width + perByte - 1) / perByte
        var data = Data(count: (rowBytes + 1) * height)
        data.withUnsafeMutableBytes { out in
            for y in 0..<height {
                let start = y * (rowBytes + 1)
                out[start] = 0
                for x in 0..<width {
                    let value = newIndex[Int(indices[y * width + x])]
                    let shift = 8 - depth * (x % perByte + 1)
                    out[start + 1 + x / perByte] |= value << shift
                }
            }
        }
        return data
    }

    /// The zlib format: a header, the raw deflate stream that Compression makes, and the Adler-32 checksum.
    static func zlib(_ data: Data) throws -> Data {
        // CMF 0x78: deflate with a 32 KB window. FLG 0x9C: default level, and the two together divide by 31.
        var out = Data([0x78, 0x9C])
        out.append(try deflate(data))
        out.appendBigEndian(adler32(data))
        return out
    }

    static func deflate(_ data: Data) throws -> Data {
        var stream = compression_stream(dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!, dst_size: 0,
                                        src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!, src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_ENCODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { throw Failure.compression }
        defer { compression_stream_destroy(&stream) }
        var out = Data()
        let size = 65_536
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        defer { buffer.deallocate() }
        // Rows and profiles are never empty.
        guard !data.isEmpty else { throw Failure.compression }
        return try data.withUnsafeBytes { (input: UnsafeRawBufferPointer) -> Data in
            guard let start = input.bindMemory(to: UInt8.self).baseAddress else { throw Failure.compression }
            stream.src_ptr = start
            stream.src_size = input.count
            while true {
                stream.dst_ptr = buffer
                stream.dst_size = size
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                out.append(buffer, count: size - stream.dst_size)
                switch status {
                case COMPRESSION_STATUS_OK: continue
                case COMPRESSION_STATUS_END: return out
                default: throw Failure.compression
                }
            }
        }
    }

    static func adler32(_ data: Data) -> UInt32 {
        var a: UInt32 = 1, b: UInt32 = 0
        // 5552 bytes is the most that can be added before the sums could overflow (RFC 1950).
        data.withUnsafeBytes { bytes in
            var at = 0
            while at < bytes.count {
                let end = min(at + 5552, bytes.count)
                for i in at..<end {
                    a += UInt32(bytes[i])
                    b += a
                }
                a %= 65_521
                b %= 65_521
                at = end
            }
        }
        return b << 16 | a
    }

    static let crcTable: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32<Bytes: Sequence>(_ bytes: Bytes) -> UInt32 where Bytes.Element == UInt8 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in bytes { c = crcTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}

extension Data {
    mutating func appendBigEndian(_ value: UInt32) {
        append(contentsOf: [UInt8(value >> 24), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)])
    }

    /// Length, name, content and a checksum of name and content.
    mutating func appendChunk(_ name: String, _ content: Data) throws {
        guard content.count <= Int(Int32.max) else { throw PNGWriter.Failure.tooLarge }
        appendBigEndian(UInt32(content.count))
        let named = Data(name.utf8) + content
        append(named)
        appendBigEndian(PNGWriter.crc32(named))
    }
}
