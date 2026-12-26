import Foundation

func toLight(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
func fromLight(_ light: Double) -> Double { light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055 }

extension Balance {
    /// Gentle, and only part of the way: a dark evening should still be an evening, and a white beach stays white.
    public init(for m: Measured) {
        // Between these two the light is left as it is.
        let middle = max(m.p50, 0.02)
        var stops = 0.5 * log2(toLight(min(max(middle, 0.46), 0.7)) / toLight(middle))
        // Never brighten so much that light parts burn out.
        if stops > 0 { stops = min(stops, max(log2(0.95 / toLight(max(m.p95, 0.02))), 0)) }
        exposure = min(max(stops, -0.25), 0.7).toFourDecimals
        shadows = min(max(0.35 - m.p25, 0), 0.3).toFourDecimals

        // A cast is removed only in part, and strong colours are taken to be meant.
        func gain(_ channel: Double) -> Double {
            if m.saturation > 0.45 || channel <= 0 || m.green <= 0 { return 1 }
            return min(max(pow(m.green / channel, 0.3), 0.92), 1.08).toFourDecimals
        }
        red = gain(m.red)
        green = 1
        blue = gain(m.blue)
    }
}

/// Turns a colour in the original into a colour in the result. Every pixel goes
/// through the same steps, so a face gets the light and colour of the rest and nothing else.
public struct Developer: Sendable {
    private let balance: Balance
    private let style: Style
    private let curve: Curve

    public init(balance: Balance, style: Style) {
        self.balance = balance
        self.style = style
        curve = Curve(style.curve)
    }

    /// `extraStops` is the light of a touch at this place, see `Geometry.extraStops`.
    public func develop(_ colour: Colour, extraStops: Double = 0) -> Colour {
        let (red, green, blue) = develop(
            red: Double(colour.red) / 255, green: Double(colour.green) / 255, blue: Double(colour.blue) / 255, extraStops: extraStops
        )
        return Colour(red: Int(toByte(red)), green: Int(toByte(green)), blue: Int(toByte(blue)))
    }

    /// The same from 0 to 1. Strong colours can land outside. `toByte` cuts them off, after `ColourTable` has read in between.
    func develop(red redIn: Double, green greenIn: Double, blue blueIn: Double, extraStops: Double) -> (Double, Double, Double) {
        let gain = pow(2, balance.exposure + extraStops)
        let red = toLight(redIn) * gain * balance.red
        let green = toLight(greenIn) * gain * balance.green
        let blue = toLight(blueIn) * gain * balance.blue

        // Brightness goes through the shadows and the curve, and the colours follow in proportion.
        let light = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        let before = min(fromLight(light), 1)
        let dark = 1 - before
        let after = curve.at(before + balance.shadows * before * dark * dark * dark)
        let scale = light > 1e-6 ? toLight(after) / light : 0

        func finish(_ channel: Double, _ warmth: Double) -> Double {
            let value = scale > 0 ? fromLight(channel * scale) : after
            return (after + (value - after) * style.saturation) * warmth
        }
        return (finish(red, 1 + style.warmth), finish(green, 1), finish(blue, 1 - style.warmth))
    }
}

func toByte(_ value: Double) -> UInt8 { UInt8(min(max(value, 0), 1) * 255 + 0.5) }

/// A smooth curve through evenly spaced points that never turns back between them (Fritsch and Butland).
struct Curve: Sendable {
    private let points: [Double]
    private let slopes: [Double]

    init(_ points: [Double]) {
        self.points = points
        let steps = zip(points.dropFirst(), points).map { $0 - $1 }
        slopes = points.indices.map { i in
            if i == 0 { return steps[0] }
            if i == steps.count { return steps[i - 1] }
            let before = steps[i - 1], after = steps[i]
            return before * after <= 0 ? 0 : 2 * before * after / (before + after)
        }
    }

    func at(_ x: Double) -> Double {
        let position = min(max(x, 0), 1) * Double(points.count - 1)
        let i = min(Int(position), points.count - 2)
        let t = position - Double(i), u = 1 - t
        let start = points[i] * (1 + 2 * t) * u * u + slopes[i] * t * u * u
        return start + points[i + 1] * t * t * (3 - 2 * t) - slopes[i + 1] * t * t * u
    }
}
