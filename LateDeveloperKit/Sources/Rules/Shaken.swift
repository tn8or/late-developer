import Foundation

/// How likely it is that a whole photo is shaken or out of focus, from 0 to 1.
///
/// Sharp edges change a lot from one pixel to the next, smeared ones only over a longer way. That is measured in each
/// of 64 fields and four directions, and a small judge weighs the measurements. A photo with one sharp part, such as
/// a face in front of a blurred background, is not shaken. `tools/shaken` tells how the judge was made.
///
/// Not used for picking here: Apple's own judge already puts shaken photos last. Android's doesn't.
public enum Shaken {
    /// The longer side in pixels. A smear too short to see here doesn't show on a screen either.
    static let measuredAt = 512
    private static let fields = 8
    private static let reach = 4
    /// Changes smaller than this say more about noise than about edges.
    private static let enoughContrast = 60.0

    public static func chance(in picture: Picture) -> Double {
        let picture = picture.shrunk(toLongest: measuredAt)
        guard min(picture.width, picture.height) >= 32, let measured = measure(picture) else { return 0 }
        return judge(measured)
    }

    static func judge(_ measured: [Double]) -> Double {
        let sum = trees.reduce(start) { $0 + $1.value(for: measured) }
        return 1 / (1 + exp(-sum))
    }

    /// The numbers the judge looks at. Nil for a photo without a single clear edge, such as fog, where nobody can tell.
    static func measure(_ picture: Picture) -> [Double]? {
        let width = picture.width, height = picture.height
        let light = (0..<width * height).map { i in
            0.2126 * Double(picture.rgba[i * 4]) + 0.7152 * Double(picture.rgba[i * 4 + 1]) + 0.0722 * Double(picture.rgba[i * 4 + 2])
        }
        let rows = (0...fields).map { reach + (height - 2 * reach) * $0 / fields }
        let columns = (0...fields).map { reach + (width - 2 * reach) * $0 / fields }

        // For each field and direction: how much the light changes over one, two and four pixels.
        var near: [[Double]] = [], middle: [[Double]] = [], far: [[Double]] = []
        light.withUnsafeBufferPointer { light in
            for row in 0..<fields {
                for column in 0..<fields {
                    var changes = [[Double](), [Double](), [Double]()]
                    let count = Double((rows[row + 1] - rows[row]) * (columns[column + 1] - columns[column]))
                    for step in [1, width, width + 1, width - 1] {
                        var one = 0.0, two = 0.0, four = 0.0
                        for y in rows[row]..<rows[row + 1] {
                            for i in (y * width + columns[column])..<(y * width + columns[column + 1]) {
                                let here = light[i]
                                let a = light[i + step] - here, b = light[i + 2 * step] - here, c = light[i + 4 * step] - here
                                one += a * a
                                two += b * b
                                four += c * c
                            }
                        }
                        changes[0].append(one / count)
                        changes[1].append(two / count)
                        changes[2].append(four / count)
                    }
                    near.append(changes[0])
                    middle.append(changes[1])
                    far.append(changes[2])
                }
            }
        }

        let contrast = far.map { $0.max()! }
        var telling = contrast.indices.filter { contrast[$0] > enoughContrast }
        if telling.isEmpty { return nil }
        let share = Double(telling.count) / Double(contrast.count)
        if telling.count < 3 { telling = Array(contrast.indices.sorted { (-contrast[$0], $0) < (-contrast[$1], $1) }.prefix(3)) }

        let sharpness = telling.map { field in zip(near[field], far[field]).map { $0 / ($1 + 4) } }
        let least = sharpness.map { $0.min()! }, most = sharpness.map { $0.max()! }
        let leastOverTwo = telling.map { field in zip(middle[field], far[field]).map { $0 / ($1 + 4) }.min()! }
        let overOne = telling.map { near[$0].reduce(0, +) / (far[$0].reduce(0, +) + 16) }
        let overTwo = telling.map { middle[$0].reduce(0, +) / (far[$0].reduce(0, +) + 16) }
        let uneven = zip(least, most).map { ($1 + 0.01) / ($0 + 0.01) }
        return [least, most, overOne, overTwo, leastOverTwo].flatMap { values in [0.1, 0.5, 0.8, 0.95].map { share in at(share, of: values) } }
            + [at(0.5, of: uneven), share, contrast.reduce(0, +) / Double(contrast.count)]
    }

    /// The value that a share of the others are below, between two of them if need be.
    private static func at(_ share: Double, of values: [Double]) -> Double {
        let sorted = values.sorted(), place = share * Double(sorted.count - 1)
        let below = Int(place), above = min(below + 1, sorted.count - 1)
        return sorted[below] + (sorted[above] - sorted[below]) * (place - Double(below))
    }

    private indirect enum Tree: Sendable {
        case leaf(Double)
        case split(measurement: Int, limit: Double, below: Tree, above: Tree)

        /// `3<0.5 below above` or `=0.2`.
        init(_ words: inout ArraySlice<Substring>) {
            let word = words.removeFirst()
            if word.first == "=" {
                self = .leaf(Double(word.dropFirst())!)
            } else {
                let parts = word.split(separator: "<")
                let below = Tree(&words), above = Tree(&words)
                self = .split(measurement: Int(parts[0])!, limit: Double(parts[1])!, below: below, above: above)
            }
        }

        func value(for measured: [Double]) -> Double {
            switch self {
            case .leaf(let value): value
            case .split(let measurement, let limit, let below, let above):
                (measured[measurement] <= limit ? below : above).value(for: measured)
            }
        }
    }

    private static let start = -0.3936
    private static let trees = shakenTrees.split(separator: "\n").map { line in
        var words = line.split(separator: " ")[...]
        return Tree(&words)
    }
}

extension Picture {
    /// Averages, so nothing falls between the pixels. A smaller picture stays as it is.
    func shrunk(toLongest longest: Int) -> Picture {
        guard max(width, height) > longest else { return self }
        let newWidth = max(1, width * longest / max(width, height)), newHeight = max(1, height * longest / max(width, height))
        var out = [UInt8](repeating: 255, count: newWidth * newHeight * 4)
        rgba.withUnsafeBufferPointer { pixels in
            for y in 0..<newHeight {
                let top = y * height / newHeight, bottom = max(top + 1, (y + 1) * height / newHeight)
                for x in 0..<newWidth {
                    let left = x * width / newWidth, right = max(left + 1, (x + 1) * width / newWidth)
                    var red = 0, green = 0, blue = 0
                    for row in top..<bottom {
                        for column in left..<right {
                            let i = (row * width + column) * 4
                            red += Int(pixels[i])
                            green += Int(pixels[i + 1])
                            blue += Int(pixels[i + 2])
                        }
                    }
                    let n = (bottom - top) * (right - left), i = (y * newWidth + x) * 4
                    out[i] = UInt8(red / n)
                    out[i + 1] = UInt8(green / n)
                    out[i + 2] = UInt8(blue / n)
                }
            }
        }
        return Picture(width: newWidth, height: newHeight, rgba: out)
    }
}
