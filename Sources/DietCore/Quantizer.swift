import Foundation

/// Picks up to 256 colors for a picture and draws it with them, as TinyPNG and pngquant do.
///
/// Everything happens in premultiplied RGBA, so all fully transparent pixels are one color and the edges of a
/// transparent logo are judged by how they look, not by colors nobody sees.
public struct Quantized: Sendable {
    /// Premultiplied RGBA, one entry per color.
    public let palette: [RGBA]
    /// One index into `palette` per pixel.
    public let indices: [UInt8]
    /// How close the colors are to the picture, in decibels, each pixel taken as its nearest color without dithering. Higher is
    /// closer; identical is infinity. Dithering looks better but adds fine noise, which this would count as an error.
    public let psnr: Double
}

public struct RGBA: Hashable, Sendable {
    public var r, g, b, a: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) {
        (self.r, self.g, self.b, self.a) = (r, g, b, a)
    }

    var packed: UInt32 { UInt32(r) << 24 | UInt32(g) << 16 | UInt32(b) << 8 | UInt32(a) }
}

public enum Quantizer {
    public static let maxColors = 256
    /// How much of the error a pixel passes on to its neighbors. Less than all of it keeps flat areas calm.
    static let ditherStrength: Float = 0.8
    /// Rounds of k-means after the median cut.
    static let refinements = 3

    /// `check` is called now and then and throws to stop.
    public static func quantize(_ picture: Picture, check: () throws -> Void = {}) throws -> Quantized {
        let pixels = picture.pixels
        if let few = try exactColors(pixels, check: check) { return few }
        let palette = try choosePalette(pixels, check: check)
        return try remap(pixels, width: picture.width, palette: palette, check: check)
    }

    // MARK: - Few colors

    /// A picture that has 256 colors or fewer keeps all of them.
    static func exactColors(_ pixels: [UInt8], check: () throws -> Void) throws -> Quantized? {
        var seen: [UInt32: UInt8] = [:]
        var indices = [UInt8](repeating: 0, count: pixels.count / 4)
        var palette: [RGBA] = []
        for pixel in indices.indices {
            if pixel % 65_536 == 0 { try check() }
            let at = pixel * 4
            let color = RGBA(pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3])
            if let index = seen[color.packed] {
                indices[pixel] = index
            } else {
                guard palette.count < maxColors else { return nil }
                let index = UInt8(palette.count)
                seen[color.packed] = index
                palette.append(color)
                indices[pixel] = index
            }
        }
        return Quantized(palette: palette, indices: indices, psnr: .infinity)
    }

    // MARK: - Choosing the colors

    /// A group of similar colors and how many pixels have them.
    struct Entry {
        var r, g, b, a, weight: Float
    }

    /// Counts colors in boxes of 8 levels of red, green and blue and 16 of alpha, and keeps the average of each box.
    /// Half a million boxes at most, whatever the size of the picture.
    static func histogram(_ pixels: [UInt8], check: () throws -> Void) throws -> [Entry] {
        let boxes = 1 << 19
        var count = [UInt32](repeating: 0, count: boxes)
        var sums = [UInt64](repeating: 0, count: boxes * 4)
        for at in stride(from: 0, to: pixels.count, by: 4) {
            if at % 262_144 == 0 { try check() }
            let r = Int(pixels[at]), g = Int(pixels[at + 1]), b = Int(pixels[at + 2]), a = Int(pixels[at + 3])
            let box = (r >> 3) << 14 | (g >> 3) << 9 | (b >> 3) << 4 | a >> 4
            count[box] += 1
            sums[box * 4] += UInt64(r)
            sums[box * 4 + 1] += UInt64(g)
            sums[box * 4 + 2] += UInt64(b)
            sums[box * 4 + 3] += UInt64(a)
        }
        var entries: [Entry] = []
        for box in 0..<boxes where count[box] > 0 {
            let n = Float(count[box])
            entries.append(Entry(r: Float(sums[box * 4]) / n, g: Float(sums[box * 4 + 1]) / n, b: Float(sums[box * 4 + 2]) / n,
                                 a: Float(sums[box * 4 + 3]) / n, weight: n))
        }
        return entries
    }

    static func choosePalette(_ pixels: [UInt8], check: () throws -> Void) throws -> [RGBA] {
        var entries = try histogram(pixels, check: check)
        var centers = try medianCut(&entries, check: check)
        for _ in 0..<refinements { centers = try refine(entries, centers, check: check) }
        // Rounded, and premultiplied colors never have more color than alpha.
        var palette: [RGBA] = []
        var seen = Set<RGBA>()
        for c in centers {
            let a = round255(c.a)
            let color = RGBA(min(round255(c.r), a), min(round255(c.g), a), min(round255(c.b), a), a)
            if seen.insert(color).inserted { palette.append(color) }
        }
        // Fully transparent is always there: no pixel that is invisible becomes visible.
        if pixels.indices.contains(3), stride(from: 3, to: pixels.count, by: 4).contains(where: { pixels[$0] == 0 }),
           !seen.contains(RGBA(0, 0, 0, 0)) {
            if palette.count == maxColors { palette.removeLast() }
            palette.append(RGBA(0, 0, 0, 0))
        }
        return palette
    }

    private static func round255(_ value: Float) -> UInt8 { UInt8(max(0, min(255, value.rounded()))) }

    /// Splits the colors into boxes, always the box with the largest error, along its widest side, until there are 256.
    static func medianCut(_ entries: inout [Entry], check: () throws -> Void) throws -> [Entry] {
        struct Box { var range: Range<Int>; var error: Float; var mean: Entry }
        func measure(_ range: Range<Int>) -> Box {
            var mean = Entry(r: 0, g: 0, b: 0, a: 0, weight: 0)
            for e in entries[range] {
                mean.r += e.r * e.weight; mean.g += e.g * e.weight; mean.b += e.b * e.weight; mean.a += e.a * e.weight
                mean.weight += e.weight
            }
            mean.r /= mean.weight; mean.g /= mean.weight; mean.b /= mean.weight; mean.a /= mean.weight
            var error: Float = 0
            for e in entries[range] { error += distance(e, mean) * e.weight }
            return Box(range: range, error: error, mean: mean)
        }
        guard !entries.isEmpty else { return [] }
        var boxes = [measure(entries.indices)]
        while boxes.count < maxColors {
            try check()
            guard let worst = boxes.indices.filter({ boxes[$0].range.count > 1 && boxes[$0].error > 0 }).max(by: { boxes[$0].error < boxes[$1].error })
            else { break }
            let box = boxes[worst]
            // The side along which the colors spread most.
            var spread: [Float] = [0, 0, 0, 0]
            for e in entries[box.range] {
                spread[0] += (e.r - box.mean.r) * (e.r - box.mean.r) * e.weight
                spread[1] += (e.g - box.mean.g) * (e.g - box.mean.g) * e.weight
                spread[2] += (e.b - box.mean.b) * (e.b - box.mean.b) * e.weight
                spread[3] += (e.a - box.mean.a) * (e.a - box.mean.a) * e.weight
            }
            let side = spread.indices.max { spread[$0] < spread[$1] } ?? 0
            let key: (Entry) -> Float = switch side {
            case 0: \.r
            case 1: \.g
            case 2: \.b
            default: \.a
            }
            entries[box.range].sort { key($0) < key($1) }
            // Half of the pixels on each side, and at least one color.
            var half = box.mean.weight / 2, cut = box.range.lowerBound
            while cut < box.range.upperBound - 1, half > 0 {
                half -= entries[cut].weight
                cut += 1
            }
            cut = max(cut, box.range.lowerBound + 1)
            boxes[worst] = measure(box.range.lowerBound..<cut)
            boxes.append(measure(cut..<box.range.upperBound))
        }
        return boxes.map(\.mean)
    }

    /// One round of k-means: every color goes to its nearest center, and each center moves to the middle of its colors.
    static func refine(_ entries: [Entry], _ centers: [Entry], check: () throws -> Void) throws -> [Entry] {
        let finder = Nearest(centers.map { (r: $0.r, g: $0.g, b: $0.b, a: $0.a) })
        var sums = [Entry](repeating: Entry(r: 0, g: 0, b: 0, a: 0, weight: 0), count: centers.count)
        for (number, e) in entries.enumerated() {
            if number % 16_384 == 0 { try check() }
            let index = finder.nearest(e.r, e.g, e.b, e.a)
            sums[index].r += e.r * e.weight; sums[index].g += e.g * e.weight
            sums[index].b += e.b * e.weight; sums[index].a += e.a * e.weight
            sums[index].weight += e.weight
        }
        return zip(centers, sums).map { center, sum in
            sum.weight > 0 ? Entry(r: sum.r / sum.weight, g: sum.g / sum.weight, b: sum.b / sum.weight, a: sum.a / sum.weight, weight: sum.weight) : center
        }
    }

    static func distance(_ x: Entry, _ y: Entry) -> Float {
        let r = x.r - y.r, g = x.g - y.g, b = x.b - y.b, a = x.a - y.a
        return r * r + g * g + b * b + a * a
    }

    // MARK: - Drawing with the colors

    /// Gives every pixel the nearest color, and passes the difference on to the pixels to the right and below
    /// (Floyd–Steinberg), so gradients do not turn into bands.
    static func remap(_ pixels: [UInt8], width: Int, palette: [RGBA], check: () throws -> Void) throws -> Quantized {
        let count = pixels.count / 4
        let height = width > 0 ? count / width : 0
        let finder = Nearest(palette.map { (r: Float($0.r), g: Float($0.g), b: Float($0.b), a: Float($0.a)) })
        var indices = [UInt8](repeating: 0, count: count)
        // The errors for this row and the next, with one pixel to spare on both sides.
        var here = [SIMD4<Float>](repeating: .zero, count: width + 2)
        var below = here
        var squares: Double = 0
        for y in 0..<height {
            try check()
            for x in 0..<width {
                let pixel = y * width + x, at = pixel * 4, slot = x + 1
                let original = SIMD4<Float>(Float(pixels[at]), Float(pixels[at + 1]), Float(pixels[at + 2]), Float(pixels[at + 3]))
                var wanted = original + here[slot]
                let a = clamp(wanted.w, 0, 255)
                // Premultiplied: never more color than alpha.
                wanted = SIMD4(clamp(wanted.x, 0, a), clamp(wanted.y, 0, a), clamp(wanted.z, 0, a), a)
                let index = finder.nearest(wanted.x, wanted.y, wanted.z, wanted.w)
                indices[pixel] = UInt8(index)
                let chosen = palette[index]
                let result = SIMD4<Float>(Float(chosen.r), Float(chosen.g), Float(chosen.b), Float(chosen.a))
                let plain = palette[finder.nearest(original.x, original.y, original.z, original.w)]
                let difference = original - SIMD4<Float>(Float(plain.r), Float(plain.g), Float(plain.b), Float(plain.a))
                squares += Double((difference * difference).sum())
                // A pixel nobody sees passes nothing on.
                guard pixels[at + 3] > 0 else { continue }
                let error = (wanted - result) * ditherStrength
                here[slot + 1] += error * (7 / 16)
                below[slot - 1] += error * (3 / 16)
                below[slot] += error * (5 / 16)
                below[slot + 1] += error * (1 / 16)
            }
            swap(&here, &below)
            for i in below.indices { below[i] = .zero }
        }
        let mean = count > 0 ? squares / Double(count * 4) : 0
        let psnr = mean == 0 ? .infinity : 10 * log10(255 * 255 / mean)
        return Quantized(palette: palette, indices: indices, psnr: psnr)
    }

    private static func clamp(_ value: Float, _ low: Float, _ high: Float) -> Float { min(max(value, low), high) }
}

/// Finds the nearest of up to 256 colors quickly: they are sorted by green, and the search stops as soon as green
/// alone is further away than the best color found.
struct Nearest {
    private let colors: [(r: Float, g: Float, b: Float, a: Float)]
    private let order: [Int]

    init(_ colors: [(r: Float, g: Float, b: Float, a: Float)]) {
        self.colors = colors
        order = colors.indices.sorted { colors[$0].g < colors[$1].g }
    }

    func nearest(_ r: Float, _ g: Float, _ b: Float, _ a: Float) -> Int {
        guard !order.isEmpty else { return 0 }
        // The first color with at least this much green.
        var low = 0, high = order.count
        while low < high {
            let middle = (low + high) / 2
            if colors[order[middle]].g < g { low = middle + 1 } else { high = middle }
        }
        var best = Float.infinity, found = order[min(low, order.count - 1)]
        var up = low, down = low - 1
        while up < order.count || down >= 0 {
            if up < order.count {
                let c = colors[order[up]], dg = c.g - g
                if dg * dg >= best { up = order.count } else {
                    let d = (c.r - r) * (c.r - r) + dg * dg + (c.b - b) * (c.b - b) + (c.a - a) * (c.a - a)
                    if d < best { best = d; found = order[up] }
                    up += 1
                }
            }
            if down >= 0 {
                let c = colors[order[down]], dg = c.g - g
                if dg * dg >= best { down = -1 } else {
                    let d = (c.r - r) * (c.r - r) + dg * dg + (c.b - b) * (c.b - b) + (c.a - a) * (c.a - a)
                    if d < best { best = d; found = order[down] }
                    down -= 1
                }
            }
        }
        return found
    }
}
