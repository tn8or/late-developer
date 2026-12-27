import Foundation

/// Finds how much a photo leans from the things in it that stand upright, such as posts, walls and door frames.
///
/// Upright lines are the ones to trust. Level ones run away from the camera and lean in a photo that is held straight,
/// so they only back up what the upright ones say. Upright lines lean too when the camera looks up or down, but then
/// to opposite sides left and right of the middle. Whenever the lines could also come from a photo that is held
/// straight, the answer is nil.
public enum Level {
    // Lengths are in longer sides of the photo.
    private static let few = 0.25
    private static let some = 0.5
    private static let many = 1.0
    private static let apart = 0.2
    /// Of all the lines of the same kind.
    private static let share = 0.5
    /// Of the lines that agree.
    private static let doubt = 0.6
    /// Degrees.
    private static let loose = 3.0

    /// Degrees the photo leans clockwise, or nil when it can't be told.
    public static func of(_ picture: Picture) -> Double? {
        let finder = LineFinder(picture)
        return exact(finder.clear()) ?? rough(finder.all())
    }

    /// From long, clear lines that agree within a degree.
    private static func exact(_ lines: [Line]) -> Double? {
        let uprights = lines.filter(\.isUpright), levels = lines.filter { !$0.isUpright }
        let all = length(uprights)
        if all < few { return nil }
        let fit = Fit.best(uprights, near: 1)
        let agree = uprights.filter(fit.isNear)
        let agreed = length(agree)
        if agreed < share * all { return nil }
        let straight = Fit.straight(near: 1).map { $0.length(uprights) }.max()!

        // Level lines that lean just as much, at right angles to the upright ones.
        let backing = length(levels.filter { abs($0.lean - fit.lean) <= 1.5 })
        let isBacked = backing >= some && backing >= share * length(levels)
        // A leaning post in front of a house that isn't.
        if abs(fit.lean) > 2, length(levels.filter { abs($0.lean) <= 1 }) > max(few, backing) { return nil }
        if isBacked, backing >= 1, straight <= doubt * (agreed + backing), agreed >= few { return fit.lean }

        // One leaning thing, such as a pair of skis, says nothing about the photo.
        let isSpread = agree.map(\.x).max()! - agree.map(\.x).min()! >= apart
        return (isSpread || isBacked) && agreed >= (isBacked ? some : many) && straight <= doubt * agreed ? fit.lean : nil
    }

    /// From many short or faint lines, as in a crate with uneven walls. They must lean the same way
    /// on both sides of the middle, which perspective alone never does, and level lines must back them up.
    private static func rough(_ lines: [Line]) -> Double? {
        let uprights = lines.filter(\.isUpright)
        let sides = [uprights.filter { $0.x < 0 }, uprights.filter { $0.x >= 0 }]
        if sides.contains(where: { length($0) < some }) { return nil }
        /// Of the side it fits worst.
        func share(_ fit: Fit) -> Double { sides.map { fit.length($0) / length($0) }.min()! }

        let fit = Fit.best(uprights, near: loose)
        let fits = share(fit)
        if abs(fit.lean) < loose || fits < Self.share || Fit.straight(near: loose).contains(where: { share($0) > doubt * fits }) { return nil }
        let sameWay = sides.allSatisfy { side in length(side.filter { fit.isNear($0) && $0.lean * fit.lean > 0 }) >= few }
        let backing = length(lines.filter { !$0.isUpright && abs($0.lean - fit.lean) <= loose })
        return sameWay && backing >= some ? fit.lean : nil
    }

    fileprivate static func length(_ lines: [Line]) -> Double { lines.reduce(0) { $0 + $1.length } }
}

/// The upright lines lean `lean` in the middle of the photo, and `fan` more for each longer side to the right.
private struct Fit {
    private static let steepest = 20
    private static let fans = 10
    private static let fan = 3.0

    var lean: Double
    var fan: Double
    var near: Double

    func isNear(_ line: Line) -> Bool { abs(line.lean - lean - fan * line.x) <= near }

    func length(_ lines: [Line]) -> Double { lines.reduce(0) { isNear($1) ? $0 + $1.length : $0 } }

    private func refined(_ lines: [Line]) -> Fit {
        let agree = lines.filter(isNear)
        let weight = Level.length(agree)
        if weight == 0 { return self }
        let x = agree.reduce(0) { $0 + $1.length * $1.x } / weight
        let lean = agree.reduce(0) { $0 + $1.length * $1.lean } / weight
        // The small number keeps the fan near nothing when the lines stand close together.
        let spread = agree.reduce(0) { $0 + $1.length * ($1.x - x) * ($1.x - x) } / weight + 0.002
        let fan = agree.reduce(0) { $0 + $1.length * ($1.x - x) * ($1.lean - lean) } / weight / spread
        return Fit(lean: lean - fan * x, fan: fan, near: near)
    }

    static func best(_ lines: [Line], near: Double) -> Fit {
        var best = Fit(lean: 0, fan: 0, near: near)
        var most = 0.0
        for turn in -steepest * 2...steepest * 2 {
            for step in -fans...fans {
                let fit = Fit(lean: Double(turn) / 2, fan: Double(step) * fan, near: near)
                let score = fit.length(lines) * (1 - Double(abs(step)) * 0.02)
                if score > most + 1e-9 {
                    best = fit
                    most = score
                }
            }
        }
        for _ in 1...3 { best = best.refined(lines) }
        return best
    }

    /// All the ways upright lines can lean in a photo held straight, whether the camera looks up or down.
    static func straight(near: Double) -> [Fit] {
        (-2...2).flatMap { turn in (-fans...fans).map { Fit(lean: Double(turn) / 2, fan: Double($0) * fan, near: near) } }
    }
}

/// A straight edge in a photo. Lengths and places are in longer sides of the photo, with the middle at 0.
private struct Line {
    var isUpright: Bool
    var lean: Double
    var length: Double
    var x: Double
}

/// Finds straight edges that are nearly upright or nearly level: neighbours that change from dark to light the same way.
private struct LineFinder {
    private static let size = 480
    private static let smallest = 40
    private static let levels = 128
    /// The least change that counts, about four times that from pixel to pixel.
    private static let clear = 56
    private static let faint = 20
    /// The least length, of the longer side.
    private static let long = 0.07
    private static let short = 0.035
    /// tan of about 22 degrees.
    private static let slant = 0.4
    /// cos of about 14 degrees.
    private static let alike = 0.97
    /// Pixels.
    private static let thickest = 1.0

    private let longer: Int
    private let width: Int
    private let height: Int
    private var across: [Int]
    private var down: [Int]
    private var strength: [Int]

    init(_ picture: Picture) {
        let side = max(picture.width, picture.height)
        longer = min(Self.size, side)
        width = picture.width * longer / side
        height = picture.height * longer / side
        across = Array(repeating: 0, count: width * height)
        down = across
        strength = across
        if width < Self.smallest || height < Self.smallest { return }

        let grey = Self.grey(picture, width: width, height: height)
        for y in 1..<height - 1 {
            for x in 1..<width - 1 {
                let i = y * width + x
                let above = i - width, below = i + width
                let right = grey[above + 1] + 2 * grey[i + 1] + grey[below + 1], left = grey[above - 1] + 2 * grey[i - 1] + grey[below - 1]
                let bottom = grey[below - 1] + 2 * grey[below] + grey[below + 1], top = grey[above - 1] + 2 * grey[above] + grey[above + 1]
                let dx = right - left, dy = bottom - top
                let size = max(abs(dx), abs(dy))
                if Double(min(abs(dx), abs(dy))) > Self.slant * Double(size) { continue }
                across[i] = dx
                down[i] = dy
                strength[i] = size
            }
        }
    }

    /// The long, clear ones.
    func clear() -> [Line] {
        var used = Array(repeating: false, count: width * height)
        return lines(least: Self.clear, shortest: Self.long, &used)
    }

    /// Short and faint ones too. The clear ones go first, so they don't melt into their surroundings.
    func all() -> [Line] {
        var used = Array(repeating: false, count: width * height)
        let clear = lines(least: Self.clear, shortest: Self.short, &used)
        return clear + lines(least: Self.faint, shortest: Self.short, &used)
    }

    private func lines(least: Int, shortest: Double, _ used: inout [Bool]) -> [Line] {
        // The strongest first, so a line starts where it is surest.
        var byStrength: [[Int]] = Array(repeating: [], count: Self.levels)
        for i in strength.indices where strength[i] >= least { byStrength[min(strength[i] / 8, Self.levels - 1)].append(i) }

        var lines: [Line] = []
        for level in byStrength.reversed() {
            for seed in level where !used[seed] {
                let isUpright = abs(across[seed]) > abs(down[seed])
                if let line = line(grow(seed, least: least, &used), shortest: shortest, isUpright: isUpright) { lines.append(line) }
            }
        }
        return lines
    }

    /// The edge pixels that hang together with `seed` and point the same way.
    private func grow(_ seed: Int, least: Int, _ used: inout [Bool]) -> [Int] {
        var found = [seed]
        used[seed] = true
        let length = size(seed)
        var x = Double(across[seed]) / length, y = Double(down[seed]) / length
        var next = 0
        while next < found.count {
            let at = found[next]
            next += 1
            for row in -1...1 {
                for column in -1...1 {
                    let i = at + row * width + column
                    if used[i] || strength[i] < least { continue }
                    let size = size(i)
                    let dx = Double(across[i]), dy = Double(down[i])
                    if dx * x + dy * y < Self.alike * size * (x * x + y * y).squareRoot() { continue }
                    used[i] = true
                    found.append(i)
                    x += dx / size
                    y += dy / size
                }
            }
        }
        return found
    }

    private func size(_ i: Int) -> Double { Double(across[i] * across[i] + down[i] * down[i]).squareRoot() }

    private func line(_ pixels: [Int], shortest: Double, isUpright: Bool) -> Line? {
        if Double(pixels.count) < shortest * Double(longer) { return nil }
        let n = Double(pixels.count)
        let x = Double(pixels.reduce(0) { $0 + $1 % width }) / n
        let y = Double(pixels.reduce(0) { $0 + $1 / width }) / n
        var xx = 0.0, yy = 0.0, xy = 0.0
        for i in pixels {
            let dx = Double(i % width) - x, dy = Double(i / width) - y
            xx += dx * dx
            yy += dy * dy
            xy += dx * dy
        }
        // The way the pixels stretch the most.
        let angle = atan2(2 * xy, xx - yy) / 2
        let alongX = cos(angle), alongY = sin(angle)
        var first = 0.0, last = 0.0, off = 0.0
        for i in pixels {
            let dx = Double(i % width) - x, dy = Double(i / width) - y
            let along = dx * alongX + dy * alongY, aside = dy * alongX - dx * alongY
            first = min(first, along)
            last = max(last, along)
            off += aside * aside
        }
        let length = (last - first) / Double(longer)
        if length < shortest || (off / n).squareRoot() > Self.thickest { return nil }
        var lean = angle * 180 / .pi
        if isUpright { lean += lean < 0 ? 90 : -90 }
        if abs(lean) > 30 { return nil }
        return Line(isUpright: isUpright, lean: lean, length: length, x: (x + 0.5 - Double(width) / 2) / Double(longer))
    }

    /// Averages when it shrinks.
    private static func grey(_ picture: Picture, width: Int, height: Int) -> [Int] {
        var out = Array(repeating: 0, count: width * height)
        picture.rgba.withUnsafeBufferPointer { pixels in
            for y in 0..<height {
                let top = y * picture.height / height
                let bottom = max(top + 1, (y + 1) * picture.height / height)
                for x in 0..<width {
                    let left = x * picture.width / width
                    let right = max(left + 1, (x + 1) * picture.width / width)
                    var sum = 0
                    for row in top..<bottom {
                        for column in left..<right {
                            let i = (row * picture.width + column) * 4
                            sum += 299 * Int(pixels[i]) + 587 * Int(pixels[i + 1]) + 114 * Int(pixels[i + 2])
                        }
                    }
                    out[y * width + x] = sum / (1000 * (bottom - top) * (right - left))
                }
            }
        }
        return out
    }
}
