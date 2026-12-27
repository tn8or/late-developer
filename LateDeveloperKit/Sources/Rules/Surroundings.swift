/// From 0 to 255, like the channels.
func brightness(_ red: Double, _ green: Double, _ blue: Double) -> Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }

/// How bright it is around each place in a photo. Where there is a strong edge, it follows the edge, so clarity draws
/// no light rims around things (a guided filter, He, Sun and Tang). Made on a small copy, so it costs little for a large photo.
struct Surroundings: Sendable {
    /// The longer side of the small copy.
    private static let size = 256.0
    private static let reach = 4
    /// Differences much larger than this, from 0 to 255, are edges and not detail.
    private static let edge = 25.5

    private let width: Int
    private let height: Int
    /// The surroundings are the brightness itself times `share`, plus `rest`.
    private let share: [Double]
    private let rest: [Double]

    init(_ picture: Picture) {
        let shrink = min(Self.size / Double(max(picture.width, picture.height)), 1)
        let width = max(Int(Double(picture.width) * shrink + 0.5), 1), height = max(Int(Double(picture.height) * shrink + 0.5), 1)
        /// The average of the square around each value, or of the part of it that is inside the photo.
        func blurred(_ values: [Double]) -> [Double] {
            Self.averaged(Self.averaged(values, count: width, step: 1), count: height, step: width)
        }

        let small = Self.small(picture, width: width, height: height)
        let mean = blurred(small)
        let meanOfSquares = blurred(small.map { $0 * $0 })
        let shares = zip(mean, meanOfSquares).map { mean, squares in
            let variance = max(squares - mean * mean, 0)
            return variance / (variance + Self.edge * Self.edge)
        }
        share = blurred(shares)
        rest = blurred(zip(mean, shares).map { $0 * (1 - $1) })
        self.width = width
        self.height = height
    }

    /// `place` is from 0 to 1 in the photo, and `light` the brightness there.
    func at(_ place: Point, light: Double) -> Double {
        let x = min(max(place.x * Double(width) - 0.5, 0), Double(width - 1))
        let y = min(max(place.y * Double(height) - 0.5, 0), Double(height - 1))
        let left = Int(x), top = Int(y)
        let right = min(left + 1, width - 1), bottom = min(top + 1, height - 1)
        let across = x - Double(left), down = y - Double(top)
        let a = top * width + left, b = top * width + right, c = bottom * width + left, d = bottom * width + right
        let ofA = (1 - across) * (1 - down), ofB = across * (1 - down), ofC = (1 - across) * down, ofD = across * down
        return share.withUnsafeBufferPointer { $0[a] * ofA + $0[b] * ofB + $0[c] * ofC + $0[d] * ofD } * light
            + rest.withUnsafeBufferPointer { $0[a] * ofA + $0[b] * ofB + $0[c] * ofC + $0[d] * ofD }
    }

    /// Each value is the average of the pixels that fall in it.
    private static func small(_ picture: Picture, width: Int, height: Int) -> [Double] {
        var sums = [Double](repeating: 0, count: width * height)
        var counts = [Double](repeating: 0, count: width * height)
        picture.rgba.withUnsafeBufferPointer { pixels in
            for y in 0..<picture.height {
                let row = y * height / picture.height * width
                for x in 0..<picture.width {
                    let p = (y * picture.width + x) * 4, i = row + x * width / picture.width
                    sums[i] += brightness(Double(pixels[p]), Double(pixels[p + 1]), Double(pixels[p + 2]))
                    counts[i] += 1
                }
            }
        }
        return zip(sums, counts).map { $0 / $1 }
    }

    /// Along lines of `count` values that lie `step` apart.
    private static func averaged(_ values: [Double], count: Int, step: Int) -> [Double] {
        var averages = values
        values.withUnsafeBufferPointer { values in
            for start in 0..<values.count where start / step % count == 0 {
                var sum = 0.0, first = 0, end = 0
                for place in 0..<count {
                    while end < min(place + reach + 1, count) { sum += values[start + end * step]; end += 1 }
                    while first < place - reach { sum -= values[start + first * step]; first += 1 }
                    averages[start + place * step] = sum / Double(end - first)
                }
            }
        }
        return averages
    }
}
