import CoreGraphics
import ImageIO
import XCTest
@testable import DietCore

/// Pictures made up for the tests, as PNG files written by macOS.
enum Make {
    /// Unpremultiplied RGBA, row by row.
    static func png(width: Int, height: Int, _ color: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width * height * 4)
        for y in 0..<height { for x in 0..<width { let c = color(x, y); bytes += [c.0, c.1, c.2, c.3] } }
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                            provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return encode([image], type: "public.png")
    }

    static func encode(_ images: [CGImage], type: String) -> Data {
        let out = NSMutableData()
        let destination = CGImageDestinationCreateWithData(out, type as CFString, images.count, nil)!
        for image in images { CGImageDestinationAddImage(destination, image, nil) }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return out as Data
    }

    /// A photo-like picture: gradients in every direction with a little grain, and a soft transparent edge.
    static func gradient(width: Int = 256, height: Int = 256) -> Data {
        var dice = Dice(state: 5)
        return png(width: width, height: height) { x, y in
            let edge = min(x, y, width - 1 - x, height - 1 - y)
            let grain = Int.random(in: -6...6, using: &dice)
            func level(_ value: Int) -> UInt8 { UInt8(max(0, min(255, value + grain))) }
            return (level(x * 255 / max(width - 1, 1)), level(y * 255 / max(height - 1, 1)), level((x + y) * 255 / max(width + height - 2, 1)),
                    UInt8(min(255, edge * 32)))
        }
    }

    /// Reads a PNG back, as unpremultiplied RGBA.
    static func pixels(_ data: Data) -> (width: Int, height: Int, rgba: [UInt8])? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let width = image.width, height = image.height
        var premultiplied = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(data: &premultiplied, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (width, height, premultiplied)
    }
}

final class PNGWriterTests: XCTestCase {
    func testChecksumsMatchTheirStandards() {
        // Known values from RFC 1950 and the CRC-32 catalogue.
        XCTAssertEqual(PNGWriter.adler32(Data("Wikipedia".utf8)), 0x11E6_0398)
        XCTAssertEqual(PNGWriter.crc32(Data("123456789".utf8)), 0xCBF4_3926)
        // Longer than the 5552 bytes after which the sums are reduced.
        let long = Data(repeating: 0xFF, count: 100_000)
        var a: UInt64 = 1, b: UInt64 = 0
        for byte in long { a = (a + UInt64(byte)) % 65_521; b = (b + a) % 65_521 }
        XCTAssertEqual(PNGWriter.adler32(long), UInt32(b << 16 | a))
    }

    func testZlibHasAValidHeaderAndTrailer() throws {
        let data = Data((0..<10_000).map { UInt8($0 % 7) })
        let zlib = try PNGWriter.zlib(data)
        XCTAssertEqual((Int(zlib[0]) * 256 + Int(zlib[1])) % 31, 0)
        XCTAssertEqual(Array(zlib.suffix(4)), [UInt8(PNGWriter.adler32(data) >> 24), UInt8(PNGWriter.adler32(data) >> 16 & 0xFF),
                                               UInt8(PNGWriter.adler32(data) >> 8 & 0xFF), UInt8(PNGWriter.adler32(data) & 0xFF)])
    }

    /// Every bit depth, with and without transparency, reads back exactly in macOS.
    func testMacOSReadsBackWhatWasWritten() throws {
        for colors in [1, 2, 3, 4, 5, 16, 17, 200, 256] {
            for transparent in [false, true] {
                let palette = (0..<colors).map { i -> RGBA in
                    let a: UInt8 = transparent && i % 3 == 0 ? UInt8(i * 7 % 256) : 255
                    // Premultiplied, so never more color than alpha.
                    return RGBA(min(UInt8(i), a), min(UInt8((i * 3) % 256), a), min(UInt8(255 - i), a), a)
                }
                let width = 13, height = 7
                let indices = (0..<width * height).map { UInt8($0 % colors) }
                let png = try PNGWriter.write(width: width, height: height, palette: palette, indices: indices, profile: nil)
                let read = try XCTUnwrap(Make.pixels(png), "\(colors) colors")
                XCTAssertEqual(read.width, width)
                XCTAssertEqual(read.height, height)
                for (pixel, index) in indices.enumerated() {
                    let want = palette[Int(index)], at = pixel * 4
                    let got = RGBA(read.rgba[at], read.rgba[at + 1], read.rgba[at + 2], read.rgba[at + 3])
                    XCTAssertEqual(got.a, want.a, "\(colors) colors, pixel \(pixel)")
                    // Unpremultiplied and multiplied again by macOS: off by one at most.
                    for (g, w) in [(got.r, want.r), (got.g, want.g), (got.b, want.b)] { XCTAssertLessThanOrEqual(abs(Int(g) - Int(w)), 1) }
                }
            }
        }
    }

    func testRefusesWhatCannotBeWritten() {
        let one = [RGBA(0, 0, 0, 255)]
        XCTAssertThrowsError(try PNGWriter.write(width: 0, height: 1, palette: one, indices: [], profile: nil))
        XCTAssertThrowsError(try PNGWriter.write(width: 2, height: 1, palette: one, indices: [0], profile: nil), "too few pixels")
        XCTAssertThrowsError(try PNGWriter.write(width: 1, height: 1, palette: one, indices: [1], profile: nil), "no such color")
        XCTAssertThrowsError(try PNGWriter.write(width: 1, height: 1, palette: [], indices: [0], profile: nil))
        XCTAssertThrowsError(try PNGWriter.write(width: Int.max, height: 2, palette: one, indices: [0], profile: nil), "overflow")
    }

    func testKeepsAColorProfile() throws {
        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3)?.copyICCData() as Data?)
        let png = try PNGWriter.write(width: 1, height: 1, palette: [RGBA(255, 0, 0, 255)], indices: [0], profile: p3)
        XCTAssertTrue(Chunks.contains("iCCP", in: png))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual((image.colorSpace?.baseColorSpace ?? image.colorSpace)?.copyICCData() as Data?, p3)
    }
}

final class PictureTests: XCTestCase {
    func testReadsAPNG() throws {
        let picture = try Picture(Make.gradient(width: 20, height: 10))
        XCTAssertEqual(picture.width, 20)
        XCTAssertEqual(picture.height, 10)
        XCTAssertEqual(picture.pixels.count, 800)
        XCTAssertNil(picture.profile)
    }

    func testDrawsEveryBandInItsPlace() throws {
        // Taller than two bands and not a multiple of one, every row with its own color.
        let height = Picture.band * 2 + 37
        let png = Make.png(width: 3, height: height) { x, y in (UInt8(y % 256), UInt8(y / 256), UInt8(x * 80), 255) }
        let picture = try Picture(png)
        XCTAssertEqual(picture.pixels, Make.pixels(png)?.rgba)
        XCTAssertEqual(Array(picture.pixels[(height - 1) * 12..<(height - 1) * 12 + 4]), [UInt8((height - 1) % 256), UInt8((height - 1) / 256), 0, 255])
    }

        func testRefusesEverythingElse() throws {
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(Make.gradient(width: 4, height: 4) as CFData, nil)!, 0, nil))
        XCTAssertThrowsError(try Picture(Make.encode([image], type: "public.jpeg"))) { XCTAssertEqual($0 as? Failure, .notPNG) }
        XCTAssertThrowsError(try Picture(Data())) { XCTAssertEqual($0 as? Failure, .notPNG) }
        XCTAssertThrowsError(try Picture(Data("not a picture at all".utf8))) { XCTAssertEqual($0 as? Failure, .notPNG) }
        // Only the beginning of a PNG.
        let png = Make.gradient(width: 30, height: 30)
        XCTAssertThrowsError(try Picture(png.prefix(9)))
        XCTAssertThrowsError(try Picture(png.prefix(png.count / 2)))
    }

    func testRefusesAnimatedPNG() throws {
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(Make.gradient(width: 4, height: 4) as CFData, nil)!, 0, nil))
        let animated = Make.encode([image, image], type: "public.png")
        XCTAssertThrowsError(try Picture(animated)) { XCTAssertEqual($0 as? Failure, .animated) }
    }

    /// The size is read from the header: such a picture is never unpacked.
    func testRefusesTooLargeBeforeUnpacking() throws {
        for (width, height) in [(4097, 4096), (100_000, 200), (1, 20_000_000), (Int(Int32.max), Int(Int32.max))] {
            let png = try PNGWriter.write(width: 1, height: 1, palette: [RGBA(0, 0, 0, 255)], indices: [0], profile: nil)
            // The same file with another size in its header, and a correct checksum.
            var header = Data("IHDR".utf8)
            header.appendBigEndian(UInt32(width))
            header.appendBigEndian(UInt32(height))
            header.append(contentsOf: [1, 3, 0, 0, 0])
            var lying = png.prefix(12)
            lying.append(header)
            lying.appendBigEndian(PNGWriter.crc32(header))
            lying.append(png.dropFirst(33))
            XCTAssertThrowsError(try Picture(lying), "\(width) × \(height)") { XCTAssertEqual($0 as? Failure, .tooLarge) }
        }
        XCTAssertThrowsError(try Picture(Data(count: Picture.maxBytes + 1))) { XCTAssertEqual($0 as? Failure, .tooLarge) }
    }

    func testFindsPartsWithoutReadingPastTheEnd() {
        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        // A part that claims to be longer than everything.
        png.append(contentsOf: [0xFF, 0xFF, 0xFF, 0xFF] + Array("IHDR".utf8) + [0, 0, 0, 0])
        XCTAssertFalse(Chunks.contains("iCCP", in: png))
        XCTAssertFalse(Chunks.contains("iCCP", in: png.prefix(10)))
        XCTAssertFalse(Chunks.contains("iCCP", in: Data()))
        XCTAssertFalse(Chunks.contains("iCCP", in: png.dropFirst(3)), "a slice that does not start at zero")
    }
}

final class QuantizerTests: XCTestCase {
    func testKeepsAFewColorsExactly() throws {
        let png = Make.png(width: 40, height: 40) { x, y in ((x / 10) % 2 == 0 ? (255, 0, 0, 255) : (0, 0, 255, y < 20 ? 255 : 128)) }
        let picture = try Picture(png)
        let result = try Quantizer.quantize(picture)
        XCTAssertEqual(result.psnr, .infinity)
        XCTAssertEqual(result.palette.count, 3)
    }

    func testFindsGoodColorsForAGradient() throws {
        let picture = try Picture(Make.gradient())
        let result = try Quantizer.quantize(picture)
        XCTAssertLessThanOrEqual(result.palette.count, 256)
        XCTAssertGreaterThan(result.psnr, Compressor.minPSNR)
        XCTAssertEqual(result.indices.count, picture.width * picture.height)
        for color in result.palette { XCTAssertTrue(color.r <= color.a && color.g <= color.a && color.b <= color.a, "\(color) is not premultiplied") }
    }

    func testInvisiblePixelsStayInvisible() throws {
        let picture = try Picture(Make.gradient())
        let result = try Quantizer.quantize(picture)
        for pixel in 0..<result.indices.count where picture.pixels[pixel * 4 + 3] == 0 {
            XCTAssertEqual(result.palette[Int(result.indices[pixel])].a, 0, "pixel \(pixel)")
        }
    }

    func testFindsTheReallyNearestColor() {
        var dice = Dice(state: 7)
        let colors = (0..<256).map { _ in (r: Float.random(in: 0...255, using: &dice), g: Float.random(in: 0...255, using: &dice),
                                          b: Float.random(in: 0...255, using: &dice), a: Float.random(in: 0...255, using: &dice)) }
        let finder = Nearest(colors)
        for _ in 0..<2000 {
            let r = Float.random(in: 0...255, using: &dice), g = Float.random(in: 0...255, using: &dice)
            let b = Float.random(in: 0...255, using: &dice), a = Float.random(in: 0...255, using: &dice)
            func d(_ c: (r: Float, g: Float, b: Float, a: Float)) -> Float { (c.r - r) * (c.r - r) + (c.g - g) * (c.g - g) + (c.b - b) * (c.b - b) + (c.a - a) * (c.a - a) }
            let best = colors.map(d).min()!
            XCTAssertEqual(d(colors[finder.nearest(r, g, b, a)]), best)
        }
    }

    func testStopsWhenAsked() throws {
        let picture = try Picture(Make.gradient())
        struct Stop: Error {}
        XCTAssertThrowsError(try Quantizer.quantize(picture, check: { throw Stop() })) { XCTAssertTrue($0 is Stop) }
    }
}

final class CompressorTests: XCTestCase {
    func testMakesAGradientMuchSmallerAndReadable() throws {
        let png = Make.gradient()
        guard case .smaller(let smaller) = try Compressor.compress(png) else { return XCTFail("not smaller") }
        XCTAssertLessThan(smaller.count, png.count / 2)
        let read = try XCTUnwrap(Make.pixels(smaller))
        XCTAssertEqual(read.width, 256)
        XCTAssertEqual(read.height, 256)
    }

    func testLeavesASmallFileAlone() throws {
        let tiny = try PNGWriter.write(width: 1, height: 1, palette: [RGBA(0, 0, 0, 255)], indices: [0], profile: nil)
        XCTAssertEqual(try Compressor.compress(tiny), .alreadySmall)
        // Already written by Diet: a second time saves nothing.
        guard case .smaller(let once) = try Compressor.compress(Make.gradient()) else { return XCTFail() }
        XCTAssertEqual(try Compressor.compress(once), .alreadySmall)
    }

    /// Noise has no few colors that look like it: Diet writes it without loss, and only keeps that if it is smaller.
    func testNeverLosesQualityOnNoise() throws {
        var dice = Dice(state: 3)
        let noise = Make.png(width: 64, height: 64) { _, _ in (UInt8.random(in: 0...255, using: &dice), UInt8.random(in: 0...255, using: &dice),
                                                              UInt8.random(in: 0...255, using: &dice), 255) }
        let original = try XCTUnwrap(Make.pixels(noise))
        if case .smaller(let smaller) = try Compressor.compress(noise) {
            XCTAssertEqual(try XCTUnwrap(Make.pixels(smaller)).rgba, original.rgba)
        }
    }

    /// Damaged files are refused, never a crash. Prints the seed of a failure, so it can be repeated.
    func testAnyDamagedPNGIsReadOrRefused() throws {
        let png = Make.gradient(width: 48, height: 32)
        for seed in UInt64(1)...300 {
            var dice = Dice(state: seed)
            let data = dice.damage(png)
            do {
                if case .smaller(let smaller) = try Compressor.compress(data) { XCTAssertNotNil(Make.pixels(smaller), "seed \(seed)") }
            } catch is Failure {
            } catch {
                XCTFail("seed \(seed): \(error)")
            }
        }
    }
}
