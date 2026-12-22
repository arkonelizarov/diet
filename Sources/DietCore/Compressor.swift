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
        // The pixels of the original are let go before the new file is written.
        let (quantized, width, height, profile) = try {
            let picture = try Picture(data)
            try check()
            return (try Quantizer.quantize(picture, check: check), picture.width, picture.height, picture.profile)
        }()
        try check()
        let result: Data
        if quantized.psnr >= minPSNR {
            result = try PNGWriter.write(width: width, height: height, palette: quantized.palette, indices: quantized.indices, profile: profile)
        } else if let lossless = lossless(data) {
            result = lossless
        } else {
            return .alreadySmall
        }
        return Double(result.count) <= Double(data.count) * (1 - minSaving) ? .smaller(result) : .alreadySmall
    }

    /// The same pixels, written again by macOS, without the text and dates the file had. Unpacks the file again, so that its pixels
    /// are not kept the whole time for the few pictures that need this.
    static func lossless(_ data: Data) -> Data? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options), let image = CGImageSourceCreateImageAtIndex(source, 0, options) else {
            return nil
        }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? out as Data : nil
    }
}
