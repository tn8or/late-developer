import Foundation

func toLight(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
func fromLight(_ light: Double) -> Double { light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055 }

/// Takes about `haze` off everything but white, and less near black, so nothing dark disappears.
private func withoutHaze(_ value: Double, _ haze: Double) -> Double { value <= 0 ? 0 : (1 + haze) * value * value / (value + haze) }

/// Brightens by `gain`, but light parts slow down before white, so white fur and clouds keep their detail.
private func brightened(_ light: Double, _ gain: Double) -> Double {
    let given = light * gain
    if gain <= 1 || given <= 0.5 { return given }
    let steep = (gain - 0.5) / 0.5
    let way = min((given - 0.5) / (gain - 0.5), 1)
    return 0.5 + 0.5 * steep * way / (1 + (steep - 1) * way)
}

/// Brightness without its haze, with its light and with the shadows lifted.
private func lifted(_ brightness: Double, haze: Double, gain: Double, shadows: Double) -> Double {
    let before = min(fromLight(brightened(toLight(withoutHaze(brightness, haze)), gain)), 1)
    let dark = 1 - before
    // What is nearly black gets the least, so black stays black and its noise stays hidden.
    return before + shadows * before * before / (before + 0.03) * dark * dark * dark
}

/// How much a colour is like skin, from 0 to 1: a pale to middling red or orange, for light and dark skin alike.
private func likeSkin(_ red: Double, _ green: Double, _ blue: Double, strong: Double) -> Double {
    let range = red - min(green, blue)
    guard range > 0, red >= max(green, blue) else { return 0 }
    // In degrees round the colour circle: 0 is red, 60 is yellow and -60 is magenta.
    let hue = 60 * (green - blue) / range
    // Smooth at both ends, so `ColourTable` can read in between.
    func fade(_ value: Double) -> Double {
        let way = min(max(value, 0), 1)
        return way * way * (3 - 2 * way)
    }
    return min(fade((hue + 60) / 50), fade((60 - hue) / 30)) * fade(strong / 0.15) * fade((0.9 - strong) / 0.35)
}

extension Balance {
    /// In stops. How much lighter a face may get, the same for everyone: with more, people with dark skin
    /// come out with lighter skin than they have, and nobody can tell dark skin from poor light.
    private static let mostForFaces = 0.5

    private static let mostShadows = 1.5

    /// What the faces allow. Takes the light and the shadows down until no face gets too much, and then lifts the shadows until
    /// no dark face ends up darker than in the original, as it would in front of a bright window. If both can't be had, the first counts.
    private static func fitted(
        _ stops: Double, _ shadows: Double, haze: Double, curve: Curve, to faces: [Double]
    ) -> (stops: Double, shadows: Double, haze: Double) {
        /// How much lighter a face gets, in stops.
        func gain(_ face: Double, _ stops: Double, _ shadows: Double, _ haze: Double) -> Double {
            let face = max(face, 0.02)
            return log2(toLight(curve.at(lifted(face, haze: haze, gain: pow(2, stops), shadows: shadows))) / toLight(face))
        }
        func isTooLight(_ stops: Double, _ shadows: Double, _ haze: Double) -> Bool {
            faces.contains { gain($0, stops, shadows, haze) > mostForFaces }
        }
        // A light face may come down with a photo that is too bright.
        func isTooDark(_ stops: Double, _ shadows: Double, _ haze: Double) -> Bool {
            faces.contains { gain($0, stops, shadows, haze) < -0.25 * ramp($0, 0.4, 0.6) }
        }

        // Clearing haze takes the most from what is dark, more than the shadows can always give back.
        let haze = lastWhere(from: 0, to: haze) { !isTooDark(min(stops, 0), mostShadows, $0) }
        let share = lastWhere(from: 0, to: 1) { !isTooLight(max(stops, 0) * $0, shadows * $0, haze) }
        let stops = stops > 0 ? stops * share : stops, shadows = shadows * share
        let needed = lastWhere(from: shadows, to: mostShadows) { isTooDark(stops, $0, haze) }
        return (stops, min(needed, lastWhere(from: shadows, to: mostShadows) { !isTooLight(max(stops, 0), $0, haze) }), haze)
    }

    /// The last value where `isTrue`, if it is true up to some point and false from there. `start` if it never is.
    private static func lastWhere(from start: Double, to end: Double, _ isTrue: (Double) -> Bool) -> Double {
        if isTrue(end) { return end }
        var (least, most) = (start, end)
        for _ in 0..<30 {
            let middle = (least + most) / 2
            if isTrue(middle) { least = middle } else { most = middle }
        }
        return least
    }

    /// As much as the photo needs, and only part of the way: a good photo is left almost alone,
    /// a dark evening should still be an evening, and a white beach stays white.
    /// `faces` is how light each face is, see `Picture.light(ofFace:)`. The curve of `style` counts too, as it makes light faces lighter and dark ones darker.
    public init(for m: Measured, faces: [Double], style: Style) {
        // From 0 for a photo with both dark and light in it, to 1 for one that is all alike.
        let flat = min(max((0.85 - (m.p95 - m.p5)) / 0.5, 0), 1)
        let haze = min(max(0.6 * flat * (m.p5 - 0.15), 0), 0.08)
        func cleared(_ value: Double) -> Double { max(withoutHaze(value, haze), 0.02) }

        // Between 0.46 and 0.7 the middle is left as it is.
        let middle = cleared(m.p50), bright = cleared(m.p95)
        var stops = 0.7 * log2(toLight(min(max(middle, 0.46), 0.7)) / toLight(middle))
        // The lightest parts should be nearly white, unless they are dark because they are full of colour, like a deep blue sky.
        let pale = min(max((0.55 - m.saturation) / 0.25, 0), 1)
        if bright < 0.92 { stops = max(stops, 0.5 * pale * log2(toLight(0.92) / toLight(bright))) }
        // Light parts slow down before white, see `brightened`, but too much would still wash them out.
        if stops > 0 { stops = min(stops, max(log2(1 / toLight(bright)), 0)) }
        // Dim and full of colour is the light of a stage or an evening. That is the mood, so most of it stays.
        let mood = 0.65 * min(max((m.saturation - 0.4) / 0.1, 0), 1) * min(max((0.85 - m.p95) / 0.15, 0), 1)
        // A photo that is full of colour looks bright as it is. With more light and all the colour of the style, grass turns neon.
        let vibrant = min(max((m.saturation - 0.4) / 0.2, 0), 1)
        let kept = 1 - max(mood, 0.6 * vibrant)
        if stops > 0 { stops *= kept }
        stops = min(max(stops, -0.25), 1)
        // The darker the dark quarter, the more it is lifted: a black dog by a window should be seen.
        let lift = min(max(6 * kept * (0.38 - cleared(m.p25)), 0), Self.mostShadows)
        let fitted = Self.fitted(stops, lift, haze: haze, curve: Curve(style.curve), to: faces)
        stops = fitted.stops
        exposure = stops.toFourDecimals
        shadows = fitted.shadows.toFourDecimals
        self.haze = fitted.haze.toFourDecimals
        let ofStyle = style.saturation > 1 ? (1 + (style.saturation - 1) * (1 - 0.6 * vibrant)) / style.saturation : 1
        colour = (ofStyle + 0.35 * max(flat, 0.5) * min(max((0.45 - m.saturation) / 0.3, 0), 1)).toFourDecimals

        // Faces are never altered, and clarity would draw every line in them. Brightening brings out detail and noise by itself.
        clarity = !faces.isEmpty ? 0 : ((0.55 + 0.15 * flat) * (1 - 0.35 * min(max(stops, 0), 1))).toFourDecimals
        // More colour would make people pink.
        skin = faces.isEmpty ? 0 : 1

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
/// through the same steps, so a face gets the light of the rest and nothing else. In a photo with faces,
/// everything with the colour of skin is left out when the colours are brought out, whoever or whatever it is.
public struct Developer: Sendable {
    private let balance: Balance
    private let style: Style
    private let curve: Curve
    private let saturation: Double

    public init(balance: Balance, style: Style) {
        self.balance = balance
        self.style = style
        curve = Curve(style.curve)
        saturation = style.saturation * balance.colour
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
        let red = toLight(redIn) * balance.red
        let green = toLight(greenIn) * balance.green
        let blue = toLight(blueIn) * balance.blue

        // Brightness loses its haze, gets its light, and goes through the shadows and the curve, and the colours follow in proportion.
        let light = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        let after = curve.at(lifted(fromLight(light), haze: balance.haze, gain: gain, shadows: balance.shadows))
        let scale = light > 1e-6 ? toLight(after) / light : 0

        let r = scale > 0 ? fromLight(red * scale) : after
        let g = scale > 0 ? fromLight(green * scale) : after
        let b = scale > 0 ? fromLight(blue * scale) : after

        // Pale colours gain the most, and what is already strong much less, so yellow wood and green grass don't glow.
        let most = max(r, g, b)
        let strong = most > 0 ? (most - min(r, g, b)) / most : 0
        let spared = saturation > 1 && balance.skin > 0 ? balance.skin * likeSkin(r, g, b, strong: strong) : 0
        let more = saturation > 1 ? 1 + (saturation - 1) * (1 - 0.8 * strong) * (1 - spared) : saturation
        return ((after + (r - after) * more) * (1 + style.warmth), after + (g - after) * more, (after + (b - after) * more) * (1 - style.warmth))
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
