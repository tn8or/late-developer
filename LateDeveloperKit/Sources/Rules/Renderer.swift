import Foundation

/// Pixels row by row, four bytes each: red, green, blue, alpha, with the sRGB curve.
public struct Picture: Sendable {
    public var width: Int
    public var height: Int
    public var rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
        precondition(rgba.count == width * height * 4)
        self.width = width
        self.height = height
        self.rgba = rgba
    }
}

/// In a detail that stands out this much, from 0 to 255, clarity brings out half as much as in a faint one.
private let soft = 12.0

/// Draws the result of a recipe. Works on a preview and on the full original alike,
/// since a recipe has no sizes in pixels. A blurred background needs the `Depth` of the photo, and is left out without it. Runs on the processor, so it works in the background too.
public struct Renderer: Sendable {
    /// The size of the result.
    public let width: Int
    public let height: Int

    private let original: Picture
    private let geometry: Geometry
    private let developer: Developer
    private let table: ColourTable
    private let clarity: Double
    private let surroundings: Surroundings?
    /// About how much the light of the recipe brightens a channel, with 255 taken to 1.
    private let toWhite: Double
    /// How much of a detail the recipe takes where it is this light, as light fur is squeezed together towards white.
    private let lost: [Double]
    private let bokeh: Bokeh?

    public init(_ original: Picture, _ recipe: Recipe, depth: Depth? = nil) {
        self.original = original
        width = Self.size(original.width, recipe.crop?.width)
        height = Self.size(original.height, recipe.crop?.height)
        geometry = Geometry(width: Double(original.width), height: Double(original.height), crop: recipe.crop, touch: recipe.touch)
        developer = Developer(balance: recipe.balance, style: recipe.style)
        table = ColourTable(developer)
        clarity = recipe.balance.clarity
        surroundings = clarity > 0 ? Surroundings(original) : nil
        toWhite = pow(2, recipe.balance.exposure / 2.2) / 255
        lost = clarity > 0 ? developer.lostDetail() : []
        bokeh = Bokeh(original, recipe.touch, depth)
    }

    public func picture() -> Picture { Picture(width: width, height: height, rgba: rows(0..<height)) }

    /// Only some of the rows, so a large photo can be saved in strips.
    public func rows(_ rows: Range<Int>) -> [UInt8] {
        let fullWidth = original.width, fullHeight = original.height
        return [UInt8](unsafeUninitializedCapacity: width * rows.count * 4) { out, count in
            original.rgba.withUnsafeBufferPointer { pixels in
                var next = 0
                for row in rows {
                    for column in 0..<width {
                        let source = geometry.source(
                            of: Point(x: (Double(column) + 0.5) / Double(width), y: (Double(row) + 0.5) / Double(height))
                        )
                        // Between four pixels of the original.
                        let x = min(max(source.x * Double(fullWidth) - 0.5, 0), Double(fullWidth - 1))
                        let y = min(max(source.y * Double(fullHeight) - 0.5, 0), Double(fullHeight - 1))
                        let left = Int(x), top = Int(y)
                        let right = min(left + 1, fullWidth - 1), bottom = min(top + 1, fullHeight - 1)
                        let a = (top * fullWidth + left) * 4, b = (top * fullWidth + right) * 4
                        let c = (bottom * fullWidth + left) * 4, d = (bottom * fullWidth + right) * 4
                        let across = Float(x - Double(left)), down = Float(y - Double(top))

                        func mix(_ channel: Int) -> Float {
                            let topLeft = Float(pixels[a + channel]), bottomLeft = Float(pixels[c + channel])
                            let upper = topLeft + (Float(pixels[b + channel]) - topLeft) * across
                            let lower = bottomLeft + (Float(pixels[d + channel]) - bottomLeft) * across
                            return upper + (lower - upper) * down
                        }
                        var red = mix(0), green = mix(1), blue = mix(2)

                        bokeh?.over(source, &red, &green, &blue)

                        if let surroundings {
                            let light = brightness(Double(red), Double(green), Double(blue))
                            let around = surroundings.at(source, light: light)
                            let detail = light - around
                            // What stands out as lighter gets less and less towards white, so clouds and hazy skies aren't washed out.
                            let near = min(light * toWhite, 1)
                            let room = detail > 0 ? 1 - near * near * near * near : 1
                            // What stands out a lot already gets a smaller share, so wood grain and fur don't turn harsh.
                            // What the recipe is about to take is given back first, so pale fur isn't washed out.
                            let back = lost[min(max(Int(around), 0), 255)]
                            let clearer = light + detail * room * (clarity * soft / (soft + abs(detail)) + back)
                            // The same for all three, and never past the top of any, so the colour stays the same.
                            let scale = light < 1 ? 1 : Float(min(max(clearer / light, 0), 255 / Double(max(red, green, blue))))
                            red = min(red * scale, 255)
                            green = min(green * scale, 255)
                            blue = min(blue * scale, 255)
                        }

                        let stops = geometry.extraStops(at: source)
                        if stops > 0 {
                            let exact = developer.develop(
                                red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, extraStops: stops
                            )
                            out[next] = toByte(exact.0)
                            out[next + 1] = toByte(exact.1)
                            out[next + 2] = toByte(exact.2)
                        } else {
                            (out[next], out[next + 1], out[next + 2]) = table.at(red, green, blue)
                        }
                        out[next + 3] = 255
                        next += 4
                    }
                }
            }
            count = width * rows.count * 4
        }
    }

    private static func size(_ full: Int, _ share: Double?) -> Int { max(Int(Double(full) * (share ?? 1) + 0.5), 1) }
}

/// Results for evenly spaced colours, with the rest read in between. Much faster than the exact maths for millions of pixels.
struct ColourTable {
    private static let size = 41
    private static let step = Float(size - 1) / 255
    private let values: [Float]

    init(_ developer: Developer) {
        let last = Double(Self.size - 1)
        var values: [Float] = []
        values.reserveCapacity(Self.size * Self.size * Self.size * 3)
        for red in 0..<Self.size {
            for green in 0..<Self.size {
                for blue in 0..<Self.size {
                    let out = developer.develop(red: Double(red) / last, green: Double(green) / last, blue: Double(blue) / last, extraStops: 0)
                    values.append(Float(out.0 * 255))
                    values.append(Float(out.1 * 255))
                    values.append(Float(out.2 * 255))
                }
            }
        }
        self.values = values
    }

    /// From 0 to 255, in and out.
    func at(_ red: Float, _ green: Float, _ blue: Float) -> (UInt8, UInt8, UInt8) {
        let size = Self.size
        let r = red * Self.step, g = green * Self.step, b = blue * Self.step
        let r0 = min(Int(r), size - 2), g0 = min(Int(g), size - 2), b0 = min(Int(b), size - 2)
        let start = ((r0 * size + g0) * size + b0) * 3
        let x = r - Float(r0), y = g - Float(g0), z = b - Float(b0)

        return values.withUnsafeBufferPointer { values in
            func side(_ i: Int) -> Float {
                let low = values[i] + (values[i + 3] - values[i]) * z
                let next = i + size * 3
                return low + (values[next] + (values[next + 3] - values[next]) * z - low) * y
            }
            func between(_ i: Int) -> UInt8 {
                let near = side(i)
                return UInt8(min(max(near + (side(i + size * size * 3) - near) * x, 0), 255) + 0.5)
            }
            return (between(start), between(start + 1), between(start + 2))
        }
    }
}
