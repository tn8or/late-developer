/// 0 to 255 per channel, with the sRGB curve.
public struct Colour: Equatable, Sendable {
    public var red: Int
    public var green: Int
    public var blue: Int

    public init(red: Int, green: Int, blue: Int) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

/// Light and colour in a photo, measured on a small copy. All from 0 to 1.
public struct Measured: Equatable, Sendable {
    /// Brightness that 5, 25, 50 and 95 percent of the photo is at or below.
    public var p5, p25, p50, p95: Double
    public var saturation: Double
    public var red, green, blue: Double

    var values: [Double] { [p5, p25, p50, p95, saturation, red, green, blue] }
}

extension Measured {
    /// `pixels` must not be empty.
    public init(pixels: [Colour]) {
        var histogram = [Int](repeating: 0, count: 256)
        var red = 0, green = 0, blue = 0
        var saturation = 0.0
        for p in pixels {
            let light = 0.2126 * Double(p.red) + 0.7152 * Double(p.green) + 0.0722 * Double(p.blue)
            histogram[Int(light + 0.5)] += 1
            red += p.red
            green += p.green
            blue += p.blue
            let most = max(p.red, p.green, p.blue)
            if most > 0 { saturation += Double(most - min(p.red, p.green, p.blue)) / Double(most) }
        }
        let n = Double(pixels.count)
        func percentile(_ share: Double) -> Double {
            var count = 0
            let value = histogram.firstIndex { count += $0; return Double(count) >= share * n }
            return Double(value ?? 255) / 255
        }
        self.init(
            p5: percentile(0.05), p25: percentile(0.25), p50: percentile(0.5), p95: percentile(0.95),
            saturation: saturation / n, red: Double(red) / n / 255, green: Double(green) / n / 255, blue: Double(blue) / n / 255
        )
    }

    /// The photos of a series taken together.
    static func average(_ all: [Measured]) -> Measured {
        let v = (0..<8).map { i in all.map { $0.values[i] }.reduce(0, +) / Double(all.count) }
        return Measured(p5: v[0], p25: v[1], p50: v[2], p95: v[3], saturation: v[4], red: v[5], green: v[6], blue: v[7])
    }
}

extension Picture {
    /// How light a face is, from 0 to 1: the median of its middle half each way, without hair and background. `face` is a part of the picture.
    public func light(ofFace face: Box) -> Double {
        func middle(_ start: Double, _ length: Double, _ size: Int) -> Range<Int> {
            let from = min(max(Int((start + length / 4) * Double(size)), 0), size - 1)
            return from..<min(max(Int(((start + length * 3 / 4) * Double(size)).rounded(.up)), from + 1), size)
        }
        let columns = middle(face.x, face.width, width), rows = middle(face.y, face.height, height)
        // Some thousand pixels are plenty.
        let step = max(1, min(columns.count, rows.count) / 50)
        return Measured(pixels: stride(from: rows.lowerBound, to: rows.upperBound, by: step).flatMap { y in
            stride(from: columns.lowerBound, to: columns.upperBound, by: step).map { x in
                let i = (y * width + x) * 4
                return Colour(red: Int(rgba[i]), green: Int(rgba[i + 1]), blue: Int(rgba[i + 2]))
            }
        }).p50
    }
}
