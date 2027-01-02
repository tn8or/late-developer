import Foundation

/// How much of what can be seen in a photo its recipe changes. A copy that looks like the original is only the same photo twice.
public enum Change {
    /// Rows to compare, spread over the photo. That is plenty, and much faster than all of them.
    private static let rows = 48

    /// Whether a copy would be clearly another picture than `original`. A touch or another moment always makes it one.
    public static func isEnough(from original: Picture, by recipe: Recipe) -> Bool {
        recipe.touch != nil || recipe.moment != nil || amount(from: original, by: recipe) >= 1
    }

    /// Light, colour, crop and turn together, where 1 is enough. Leaves out the touch and the moment.
    static func amount(from original: Picture, by recipe: Recipe) -> Double {
        let crop = recipe.crop ?? .whole
        return colours(from: original, by: recipe) / Proposals.copyColour
            + (1 - crop.width * crop.height) / Proposals.copyAreaLost + abs(crop.angle) / Proposals.copyDegrees
    }

    /// How far the colours move, in hundredths of the way from black to white. Large changes count the most, so one in part of the photo isn't lost.
    private static func colours(from original: Picture, by recipe: Recipe) -> Double {
        let renderer = Renderer(original, Recipe(balance: recipe.balance, style: recipe.style))
        let step = max(original.height / rows, 1), width = original.width
        var sum = 0.0, count = 0
        for row in stride(from: step / 2, to: original.height, by: step) {
            let after = renderer.rows(row..<row + 1), start = row * width * 4
            for i in stride(from: 0, to: width * 4, by: 4) {
                let a = seen(original.rgba[start + i], original.rgba[start + i + 1], original.rgba[start + i + 2])
                let b = seen(after[i], after[i + 1], after[i + 2])
                sum += (a.0 - b.0) * (a.0 - b.0) + (a.1 - b.1) * (a.1 - b.1) + (a.2 - b.2) * (a.2 - b.2)
            }
            count += width
        }
        return 100 * (sum / Double(count)).squareRoot()
    }

    private static let light = (0...255).map { toLight(Double($0) / 255) }

    /// A colour in Oklab, where the same distance looks about equally large everywhere. See https://bottosson.github.io/posts/oklab/.
    private static func seen(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> (Double, Double, Double) {
        let r = light[Int(red)], g = light[Int(green)], b = light[Int(blue)]
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }
}
