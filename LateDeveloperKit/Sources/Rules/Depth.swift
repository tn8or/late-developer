/// How near everything in a photo is, from 0 (endlessly far away) to 1 (the nearest there is), row by row.
public struct Depth: Sendable {
    public let width: Int
    public let height: Int
    private let near: [Float]

    init(width: Int, height: Int, near: [Float]) {
        precondition(near.count == width * height)
        self.width = width
        self.height = height
        self.near = near
    }

    /// From a model's answer, where 0 is endlessly far away and the rest has no fixed scale. Nil if it saw no difference.
    public init?(width: Int, height: Int, answer: [Float]) {
        guard let nearest = answer.max(), nearest > 0, nearest.isFinite else { return nil }
        self.init(width: width, height: height, near: answer.map { min(max($0 / nearest, 0), 1) })
    }

    /// Between the values around a place, which is from 0 to 1 in the photo.
    public func at(_ x: Double, _ y: Double) -> Double {
        let column = min(max(x * Double(width) - 0.5, 0), Double(width - 1))
        let row = min(max(y * Double(height) - 0.5, 0), Double(height - 1))
        let left = Int(column), top = Int(row)
        let right = min(left + 1, width - 1), bottom = min(top + 1, height - 1)
        let across = column - Double(left), down = row - Double(top)
        return near.withUnsafeBufferPointer { near in
            let topLeft = Double(near[top * width + left]), bottomLeft = Double(near[bottom * width + left])
            let upper = topLeft + (Double(near[top * width + right]) - topLeft) * across
            let lower = bottomLeft + (Double(near[bottom * width + right]) - bottomLeft) * across
            return upper + (lower - upper) * down
        }
    }

    /// The value that this share of all places is farther away than.
    func share(_ share: Double) -> Double { Double(near.sorted()[Int(Double(near.count - 1) * share)]) }
}

/// How far behind `limit` something is, from 0 to 1, where 1 is as far as can be. A lens blurs in the same proportion.
/// A little behind is not counted, because the depth is not that exact.
func behind(_ near: Double, limit: Double) -> Double { min(max((limit - 0.03 - near) / limit, 0), 1) }

/// The body of the subject: what hangs together in the middle of its box, without a jump in depth.
struct Body {
    private static let size = 160

    let box: Box
    /// How near the middle of it is.
    let near: Double
    /// Nearly all of it is nearer than this.
    let limit: Double
    /// Most of it is nearer than this. A lens that is set on it lets the far end go soft.
    let focus: Double
    private let inside: [Bool]

    init(_ depth: Depth, box: Box) {
        let size = Self.size
        let values = (0..<size * size).map { i in
            let place = Self.place(i, in: box)
            return depth.at(place.x, place.y)
        }
        let core = values.indices.filter { i in
            let x = (Double(i % size) + 0.5) / Double(size) * 2 - 1, y = (Double(i / size) + 0.5) / Double(size) * 2 - 1
            return x * x + y * y < 0.3
        }
        let from = Self.nearPart(core.map { values[$0] }.sorted())
        let nearest = core.map { values[$0] }.filter { $0 >= from }.sorted()
        let near = nearest[nearest.count / 2]

        var inside = [Bool](repeating: false, count: values.count)
        var next = core.filter { values[$0] >= from }
        for i in next { inside[i] = true }
        while let i = next.popLast() {
            func reach(_ j: Int) {
                if !inside[j] && abs(values[j] - values[i]) < 0.02 * near && values[j] > 0.45 * near {
                    inside[j] = true
                    next.append(j)
                }
            }
            if i % size > 0 { reach(i - 1) }
            if i % size < size - 1 { reach(i + 1) }
            if i >= size { reach(i - size) }
            if i < size * (size - 1) { reach(i + size) }
        }
        let body = values.indices.filter { inside[$0] }.map { values[$0] }.sorted()
        limit = body[Int(Double(body.count) * 0.05)]
        focus = body[Int(Double(body.count) * 0.25)]
        self.box = box
        self.near = near
        self.inside = inside
    }

    /// The places in the photo that belong to it.
    var places: [Point] { inside.indices.filter { inside[$0] }.map { Self.place($0, in: box) } }

    func contains(_ x: Double, _ y: Double) -> Bool {
        let size = Self.size
        let column = Int(((x - box.x) / box.width * Double(size)).rounded(.down))
        let row = Int(((y - box.y) / box.height * Double(size)).rounded(.down))
        return (0..<size).contains(column) && (0..<size).contains(row) && inside[row * size + column]
    }

    private static func place(_ i: Int, in box: Box) -> Point {
        Point(x: box.x + box.width * (Double(i % size) + 0.5) / Double(size), y: box.y + box.height * (Double(i / size) + 0.5) / Double(size))
    }

    /// Where the near part begins, if the values fall in two parts far from each other (Otsu's method). Otherwise 0.
    private static func nearPart(_ sorted: [Double]) -> Double {
        var sums = [0.0]
        for value in sorted { sums.append(sums[sums.count - 1] + value) }
        let count = sorted.count
        func low(_ part: Int) -> Double { sums[part] / Double(part) }
        func high(_ part: Int) -> Double { (sums[count] - sums[part]) / Double(count - part) }
        var best = 0, most = -1.0
        for part in count / 20..<count * 19 / 20 {
            let gap = high(part) - low(part)
            let score = gap * gap * Double(part) * Double(count - part)
            if score > most { (best, most) = (part, score) }
        }
        return high(best) - low(best) > 0.6 * high(best) ? sorted[best] : 0
    }
}
