/// How one photo is developed: plain values that both apps apply with the same maths.
public struct Recipe: Codable, Equatable, Sendable {
    public var version = 1
    public var balance: Balance
    public var style: Style
    public var crop: Crop?
    public var touch: Touch?
    /// Seconds into the photo's own video, when a frame from there is used instead of the photo. See `Sharper`.
    public var moment: Double?

    public init(balance: Balance, style: Style, crop: Crop? = nil, touch: Touch? = nil, moment: Double? = nil) {
        self.balance = balance
        self.style = style
        self.crop = crop
        self.touch = touch
        self.moment = moment
    }
}

/// What this photo needs on its own, before the style.
public struct Balance: Codable, Equatable, Sendable {
    /// In stops.
    public var exposure: Double
    /// How much dark parts are lifted, from 0 to 1.
    public var shadows: Double
    public var red: Double
    public var green: Double
    public var blue: Double
    /// How much brightness is taken off as haze, from 0 to 1.
    public var haze = 0.0
    /// Above 1 brings out the colours of a photo that is flat and grey.
    public var colour = 1.0
    /// How much small differences in brightness stand out, from 0 to 1. Always 0 for a photo with faces.
    public var clarity = 0.0
    /// How much of the extra colour is kept away from colours like skin, from 0 to 1. Always 1 for a photo with faces.
    public var skin = 0.0

    public static let none = Balance(exposure: 0, shadows: 0, red: 1, green: 1, blue: 1)
}

extension Balance {
    /// Recipes from before `haze`, `colour`, `clarity` and `skin` are read as having none of them.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        exposure = try values.decode(Double.self, forKey: .exposure)
        shadows = try values.decode(Double.self, forKey: .shadows)
        red = try values.decode(Double.self, forKey: .red)
        green = try values.decode(Double.self, forKey: .green)
        blue = try values.decode(Double.self, forKey: .blue)
        haze = try values.decodeIfPresent(Double.self, forKey: .haze) ?? 0
        colour = try values.decodeIfPresent(Double.self, forKey: .colour) ?? 1
        clarity = try values.decodeIfPresent(Double.self, forKey: .clarity) ?? 0
        skin = try values.decodeIfPresent(Double.self, forKey: .skin) ?? 0
    }
}

/// The look. The values are stored, not only the name, so a later change of a style leaves old recipes alone.
public struct Style: Codable, Equatable, Sendable {
    public var name: String
    /// Brightness out for brightness in at 0, 0.25, 0.5, 0.75 and 1.
    public var curve: [Double]
    public var saturation: Double
    /// Above 0 is warmer, below is cooler.
    public var warmth: Double
}

/// The part to keep, from 0 to 1 of the photo after turning it `angle` degrees clockwise about its middle.
public struct Crop: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var angle: Double

    public init(x: Double, y: Double, width: Double, height: Double, angle: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.angle = angle
    }

    /// The whole photo, as it is.
    public static let whole = Crop(x: 0, y: 0, width: 1, height: 1, angle: 0)
}

/// The occasional extra. Fisheye bends the picture. Light is at `x` and `y` in the original, and `radius` is a share of its longer side.
/// Bokeh blurs what is farther away than `focus` in the photo's `Depth`. Its strength is the largest radius of the blur, as a share of
/// the longer side, and `x`, `y`, `width` and `height` are where the subject is, if it isn't people.
public struct Touch: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case fisheye, light, bokeh
    }

    public var kind: Kind
    public var strength: Double
    public var x: Double?
    public var y: Double?
    public var radius: Double?
    public var width: Double?
    public var height: Double?
    public var focus: Double?
}

extension Double {
    /// Four decimals are plenty, and keep recipes small and alike.
    var toFourDecimals: Double { (self * 10_000 + 0.5).rounded(.down) / 10_000 }
}
