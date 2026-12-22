import CoreGraphics
import Foundation
import ImageIO

/// Makes a PNG smaller, or says that it is small already.
public enum Compressor {
    public enum Outcome: Equatable, Sendable {
        case smaller(Data)
        case alreadySmall
    }

    /// Below this the colors that were left out show. Chosen on test images, see docs/DEVELOPMENT.md.
    public static let minPSNR = 32.0
    /// A copy must save at least this share of the file, or it is not worth having.
    public static let minSaving = 0.05

    /// `check` is called now and then and throws to stop.
    public static func compress(_ data: Data, check: () throws -> Void = {}) throws -> Outcome {
        let picture = try Picture(data)
        try check()
        let quantized = try Quantizer.quantize(picture, check: check)
        try check()
        let result: Data
        if quantized.psnr >= minPSNR {
            result = try PNGWriter.write(width: picture.width, height: picture.height, palette: quantized.palette, indices: quantized.indices,
                                         profile: picture.profile)
        } else if let lossless = lossless(picture.image) {
            result = lossless
        } else {
            return .alreadySmall
        }
        return Double(result.count) <= Double(data.count) * (1 - minSaving) ? .smaller(result) : .alreadySmall
    }

    /// The same pixels, written again by macOS, without the text and dates the file had.
    static func lossless(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? out as Data : nil
    }
}
