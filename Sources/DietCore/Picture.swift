import CoreGraphics
import Foundation
import ImageIO

/// What can go wrong with one image, in words for the window.
public enum Failure: Error, Equatable, Sendable {
    case notPNG, animated, tooLarge, damaged, tooSlow, cannotSave

    public var message: String {
        switch self {
        case .notPNG: "Only PNG images are supported."
        case .animated: "Animated PNG images are not supported."
        case .tooLarge: "Diet takes images up to 16 megapixels and 50 MB."
        case .damaged: "This PNG could not be read."
        case .tooSlow: "Compressing took too long."
        case .cannotSave: "Could not save to ~/Diet."
        }
    }
}

/// A PNG that was dropped, read and checked. The pixels are premultiplied RGBA, 8 bits each, in `colorSpace`.
public struct Picture: Sendable {
    /// No more is read from the disk.
    public static let maxBytes = 50_000_000
    /// 4096 by 4096. A picture is held four times over while it is compressed, so this keeps it near 64 MB each.
    public static let maxPixels = 4096 * 4096

    public let width: Int
    public let height: Int
    public let pixels: [UInt8]
    /// The ICC profile to write, or nil for sRGB.
    public let profile: Data?
    /// The image as macOS read it, for the version without loss.
    let image: CGImage

    private static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    /// Checks the kind and the size before anything is decoded.
    public init(_ data: Data) throws(Failure) {
        guard data.count <= Self.maxBytes else { throw .tooLarge }
        guard data.count > Self.signature.count, data.prefix(Self.signature.count).elementsEqual(Self.signature) else { throw .notPNG }
        // The size from the file's own header, before macOS reads anything: IHDR is always the first part.
        guard data.count >= 33, Array(data[data.startIndex + 12..<data.startIndex + 16]) == Array("IHDR".utf8) else { throw .damaged }
        func number(at offset: Int) -> Int { data[data.startIndex + offset..<data.startIndex + offset + 4].reduce(0) { $0 << 8 | Int($1) } }
        let width = number(at: 16), height = number(at: 20)
        guard width > 0, height > 0 else { throw .damaged }
        let (count, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow, count <= Self.maxPixels else { throw .tooLarge }
        guard Chunks.areWhole(data) else { throw .damaged }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              CGImageSourceGetType(source) as String? == "public.png" else { throw .damaged }
        guard CGImageSourceGetCount(source) <= 1 else { throw .animated }
        // macOS draws a file that ends early and fills in the rest; such a file counts as damaged.
        guard CGImageSourceGetStatus(source) == .statusComplete, CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              properties[kCGImagePropertyPixelWidth] as? Int == width, properties[kCGImagePropertyPixelHeight] as? Int == height else { throw .damaged }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, options), image.width == width, image.height == height else { throw .damaged }

        // A profile is kept only if the file had one: macOS gives files without any a profile of its own choice.
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB)
        var space = sRGB
        var profile: Data?
        if Chunks.contains("iCCP", in: data), let own = image.colorSpace, own.model == .rgb, let icc = own.copyICCData() as Data? {
            space = own
            profile = icc
        }
        guard let space else { throw .damaged }
        var pixels = [UInt8](repeating: 0, count: count * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw .damaged }
        self.width = width
        self.height = height
        self.pixels = pixels
        self.profile = profile
        self.image = image
    }
}

/// Looks at the parts of a PNG file, without reading what is in them: 4 bytes of length, 4 of name, the content and 4 of checksum.
enum Chunks {
    /// The names of the parts in order, or nil if a part would end past the end of the file.
    static func names(in data: Data) -> [String]? {
        var names: [String] = []
        var at = 8
        while at < data.count {
            guard at <= data.count - 12 else { return nil }
            let start = data.startIndex + at
            let length = data[start..<start + 4].reduce(0) { $0 << 8 | Int($1) }
            guard length <= Int(Int32.max) else { return nil }
            names.append(String(decoding: data[start + 4..<start + 8], as: UTF8.self))
            at += 12 + length
        }
        return at == data.count ? names : nil
    }

    static func contains(_ name: String, in data: Data) -> Bool { names(in: data)?.contains(name) ?? false }

    /// A file that was cut off has no end part, or a part that would go on past its end.
    static func areWhole(_ data: Data) -> Bool { names(in: data)?.last == "IEND" }
}
