import Foundation

/// The background as a lens would blur it: more the farther away it is, and with small lights turned into round discs.
/// Made on a small copy, and only laid over the photo where it is blurred.
struct Bokeh: Sendable {
    private static let size = 800
    private static let samples = 300
    /// Less blur than this, in pixels of the small copy, is sharp.
    private static let sharp = 0.6
    private static let netting = 7

    private let width: Int
    private let height: Int
    private let radii: [Float]
    private let blurred: [Float]

    /// Nil if `touch` is something else, or nothing would be blurred.
    init?(_ picture: Picture, _ touch: Touch?, _ depth: Depth?) {
        guard let touch, touch.kind == .bokeh, let focus = touch.focus, let depth else { return nil }
        let small = picture.shrunk(to: Self.size)
        let width = small.width, height = small.height
        let most = touch.strength * Double(max(width, height))
        func place(_ i: Int) -> Point {
            Point(x: (Double(i % width) + 0.5) / Double(width), y: (Double(i / width) + 0.5) / Double(height))
        }
        var radii = (0..<width * height).map { i in
            let place = place(i)
            return most * behind(depth.at(place.x, place.y), limit: focus)
        }
        if let x = touch.x, let y = touch.y, let boxWidth = touch.width, let boxHeight = touch.height {
            let body = Body(depth, box: Box(x: x, y: y, width: boxWidth, height: boxHeight))
            let subject = radii.indices.map { i in
                let place = place(i)
                return body.contains(place.x, place.y) ? 1.0 : 0.0
            }
            radii = Self.withoutNetting(radii, width: width, height: height, subject: subject)
        }
        self.width = width
        self.height = height
        self.radii = radii.map(Float.init)
        blurred = Self.blurred(small, radii)
    }

    /// Lays the blur at `place`, from 0 to 1 in the photo, over a colour from 0 to 255.
    func over(_ place: Point, _ red: inout Float, _ green: inout Float, _ blue: inout Float) {
        let x = min(max(place.x * Double(width) - 0.5, 0), Double(width - 1))
        let y = min(max(place.y * Double(height) - 0.5, 0), Double(height - 1))
        let left = Int(x), top = Int(y)
        let a = top * width + left, b = top * width + min(left + 1, width - 1)
        let c = min(top + 1, height - 1) * width + left, d = c + b - a
        let across = Float(x - Double(left)), down = Float(y - Double(top))
        func between(_ values: [Float], _ size: Int, _ channel: Int) -> Float {
            values.withUnsafeBufferPointer { values in
                let upper = values[a * size + channel] + (values[b * size + channel] - values[a * size + channel]) * across
                let lower = values[c * size + channel] + (values[d * size + channel] - values[c * size + channel]) * across
                return upper + (lower - upper) * down
            }
        }
        let share = Float(ramp(Double(between(radii, 1, 0)), 0.3, 1.8))
        if share == 0 { return }
        red += (between(blurred, 3, 0) - red) * share
        green += (between(blurred, 3, 1) - green) * share
        blue += (between(blurred, 3, 2) - blue) * share
    }

    /// The depth only half sees thin things such as wire netting. Away from the subject they are as blurred as what is behind them.
    private static func withoutNetting(_ radii: [Double], width: Int, height: Int, subject: [Double]) -> [Double] {
        func extreme(_ values: [Double], _ pick: (Double, Double) -> Double) -> [Double] {
            func along(_ values: [Double], count: Int, step: Int) -> [Double] {
                values.withUnsafeBufferPointer { values in
                    values.indices.map { i in
                        let place = i / step % count
                        var found = values[i]
                        for other in max(place - netting, 0)...min(place + netting, count - 1) {
                            found = pick(found, values[i + (other - place) * step])
                        }
                        return found
                    }
                }
            }
            return along(along(values, count: width, step: 1), count: height, step: width)
        }
        let closed = extreme(extreme(radii, max), min)
        let near = averaged(subject, width: width, height: height, reach: netting)
        return radii.indices.map { radii[$0] + (closed[$0] - radii[$0]) * (1 - min(near[$0] * 6, 1)) }
    }

    /// Red, green and blue from 0 to 255. Averaged as light, because that is what a lens does.
    private static func blurred(_ small: Picture, _ radii: [Double]) -> [Float] {
        let width = small.width, height = small.height
        let linear = (0..<256).map { value in
            let v = Double(value) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let light = (0..<width * height * 3).map { linear[Int(small.rgba[$0 / 3 * 4 + $0 % 3])] }
        // Small spots much brighter than what is around them count for more, so they become discs.
        let bright = (0..<width * height).map { brightness(light[$0 * 3], light[$0 * 3 + 1], light[$0 * 3 + 2]) }
        let around = averaged(bright, width: width, height: height, reach: 12)
        let shine = zip(bright, around).map { 1 + 9 * ramp($0 - $1, 0.2, 0.55) * ramp($0, 0.3, 0.7) }
        let turnX = (0..<samples).map { cos(Double($0) * 2.399963) }, turnY = (0..<samples).map { sin(Double($0) * 2.399963) }

        var out = [Float](repeating: 0, count: width * height * 3)
        light.withUnsafeBufferPointer { light in
            radii.withUnsafeBufferPointer { radii in
                shine.withUnsafeBufferPointer { shine in
                    for y in 0..<height {
                        for x in 0..<width {
                            let i = y * width + x
                            let own = radii[i]
                            if own < 0.3 {
                                // Never shown itself, but next to what is blurred, for the places in between.
                                for channel in 0..<3 { out[i * 3 + channel] = Float(small.rgba[i * 4 + channel]) }
                                continue
                            }
                            let radius = max(own, 1)
                            let count = min(max(Int(4 * radius * radius), 16), samples)
                            var total = 0.0, red = 0.0, green = 0.0, blue = 0.0
                            for k in 0..<count {
                                let away = ((Double(k) + 0.5) / Double(count)).squareRoot() * radius
                                let column = Int((Double(x) + turnX[k] * away + 0.5).rounded(.down))
                                let row = Int((Double(y) + turnY[k] * away + 0.5).rounded(.down))
                                if column < 0 || row < 0 || column >= width || row >= height { continue }
                                let j = row * width + column
                                // What is sharp never bleeds into what is behind it.
                                if radii[j] < sharp { continue }
                                // It only reaches as far as its own blur does, and a light far behind doesn't shine over what is nearer.
                                var weight = min(max(radii[j] - away + 1, 0.02), 1)
                                if radii[j] <= own * 1.15 { weight *= shine[j] }
                                total += weight
                                red += weight * light[j * 3]
                                green += weight * light[j * 3 + 1]
                                blue += weight * light[j * 3 + 2]
                            }
                            if total == 0 { (total, red, green, blue) = (1, light[i * 3], light[i * 3 + 1], light[i * 3 + 2]) }
                            out[i * 3] = back(red / total)
                            out[i * 3 + 1] = back(green / total)
                            out[i * 3 + 2] = back(blue / total)
                        }
                    }
                }
            }
        }
        return out
    }

    private static func back(_ light: Double) -> Float {
        Float((light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055) * 255)
    }

    /// The average of the square around each value, or of the part of it that is inside.
    private static func averaged(_ values: [Double], width: Int, height: Int, reach: Int) -> [Double] {
        func along(_ values: [Double], count: Int, step: Int) -> [Double] {
            var out = values
            var sums = [Double](repeating: 0, count: count + 1)
            for start in values.indices where start / step % count == 0 {
                for k in 0..<count { sums[k + 1] = sums[k] + values[start + k * step] }
                for k in 0..<count {
                    let first = max(k - reach, 0), end = min(k + reach + 1, count)
                    out[start + k * step] = (sums[end] - sums[first]) / Double(end - first)
                }
            }
            return out
        }
        return along(along(values, count: width, step: 1), count: height, step: width)
    }
}
