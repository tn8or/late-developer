/// Things of another colour than the calm ground they lie on, like a toy on a lawn. The platforms only know people, animals
/// and what is in front, so without this a closer crop may cut such a thing in half.
public enum Standouts {
    /// The longer side of the small copy.
    private static let size = 64.0
    private static let dark = 0.25
    /// Of the photo. With more, it isn't something on a ground.
    private static let most = 0.2

    /// Boxes for `Scene.clutter`. None if the photo has no calm ground, since then nothing in it stands out by its colour.
    public static func of(_ picture: Picture) -> [Box] {
        let shrink = min(size / Double(max(picture.width, picture.height)), 1)
        let width = max(Int(Double(picture.width) * shrink + 0.5), 1), height = max(Int(Double(picture.height) * shrink + 0.5), 1)
        var red = [Double](repeating: 0, count: width * height), green = red, blue = red, counts = red
        picture.rgba.withUnsafeBufferPointer { pixels in
            for y in 0..<picture.height {
                let row = y * height / picture.height * width
                for x in 0..<picture.width {
                    let p = (y * picture.width + x) * 4, i = row + x * width / picture.width
                    red[i] += Double(pixels[p]) / 255
                    green[i] += Double(pixels[p + 1]) / 255
                    blue[i] += Double(pixels[p + 2]) / 255
                    counts[i] += 1
                }
            }
        }
        // Colour without light, so a shadow on the lawn is still lawn. In the dark, colours can't be told.
        let top = counts.indices.map { max(red[$0], green[$0], blue[$0]) / counts[$0] }
        let redness = Shade(counts.indices.map { (red[$0] - green[$0]) / counts[$0] / max(top[$0], dark) })
        let warmth = Shade(counts.indices.map { ((red[$0] + green[$0]) / 2 - blue[$0]) / counts[$0] / max(top[$0], dark) })
        if redness.usual > 0.05 || warmth.usual > 0.1 { return [] }
        var isOther = counts.indices.map { top[$0] > dark && (redness.isFar($0, 0.12) || warmth.isFar($0, 0.25)) }
        if Double(isOther.count { $0 }) > most * Double(isOther.count) { return [] }

        var found: [Box] = []
        for i in isOther.indices where isOther[i] {
            if let thing = thing(from: i, in: &isOther, width: width, height: height) { found.append(thing) }
        }
        // Many of them is a busy place, and there a crop always cuts something.
        return found.count > 4 ? [] : found
    }

    /// What hangs together with `start`, which is then taken out. Nil if it is too small or large, or already cut by the photo's edge.
    private static func thing(from start: Int, in isOther: inout [Bool], width: Int, height: Int) -> Box? {
        var left = [start], count = 0
        isOther[start] = false
        var (x0, x1, y0, y1) = (width, -1, height, -1)
        while let i = left.popLast() {
            let x = i % width, y = i / width
            count += 1
            (x0, x1, y0, y1) = (min(x0, x), max(x1, x), min(y0, y), max(y1, y))
            for v in max(y - 1, 0)...min(y + 1, height - 1) {
                for u in max(x - 1, 0)...min(x + 1, width - 1) where isOther[v * width + u] {
                    isOther[v * width + u] = false
                    left.append(v * width + u)
                }
            }
        }
        let share = Double(count) / Double(width * height)
        if share < 0.004 || share > 0.08 || x0 == 0 || y0 == 0 || x1 == width - 1 || y1 == height - 1 { return nil }
        // Its edges fall between the pixels of the small copy.
        return Box(
            x: Double(x0 - 1) / Double(width), y: Double(y0 - 1) / Double(height),
            width: Double(x1 - x0 + 3) / Double(width), height: Double(y1 - y0 + 3) / Double(height)
        )
    }

    /// One way colours differ. `usual` is how far a pixel usually is from the middle one.
    private struct Shade {
        private let away: [Double]
        let usual: Double

        init(_ values: [Double]) {
            func middle(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
            let ground = middle(values)
            away = values.map { abs($0 - ground) }
            usual = middle(away)
        }

        func isFar(_ i: Int, _ least: Double) -> Bool { away[i] > max(least, 4 * usual) }
    }
}
