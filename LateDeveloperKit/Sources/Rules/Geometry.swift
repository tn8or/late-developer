import Foundation

/// Where each point of the result comes from in an original of `width` by `height`.
public struct Geometry: Sendable {
    private let width: Double
    private let height: Double
    private let crop: Crop?
    private let touch: Touch?
    private let angle: Double

    public init(width: Double, height: Double, crop: Crop?, touch: Touch?) {
        self.width = width
        self.height = height
        self.crop = crop
        self.touch = touch
        angle = (crop?.angle ?? 0) * .pi / 180
    }

    public func source(of point: Point) -> Point {
        let bent = if let touch, touch.kind == .fisheye { fisheye(point, strength: touch.strength) } else { point }
        guard let crop else { return bent }
        return turn(Point(x: crop.x + bent.x * crop.width, y: crop.y + bent.y * crop.height), by: -angle)
    }

    /// Extra light at a point in the original: most in the middle, none from the touch's radius and out.
    public func extraStops(at point: Point) -> Double {
        guard let touch, touch.kind == .light, let x = touch.x, let y = touch.y, let radius = touch.radius else { return 0 }
        let distance = hypot((point.x - x) * width, (point.y - y) * height) / (radius * max(width, height))
        if distance >= 1 { return 0 }
        let fade = 1 - distance * distance
        return touch.strength * fade * fade
    }

    /// The box around `box` once the photo is turned.
    func turned(_ box: Box) -> Box {
        if angle == 0 { return box }
        let corners = corners(of: box).map { turn($0, by: angle) }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        return Box(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    func isInsidePhoto(_ frame: Box) -> Bool {
        let photo = -1e-6...1 + 1e-6
        return corners(of: frame).map { turn($0, by: -angle) }.allSatisfy { photo.contains($0.x) && photo.contains($0.y) }
    }

    private func corners(of box: Box) -> [Point] {
        [Point(x: box.x, y: box.y), Point(x: box.right, y: box.y), Point(x: box.x, y: box.bottom), Point(x: box.right, y: box.bottom)]
    }

    /// Clockwise about the middle of the photo.
    private func turn(_ point: Point, by angle: Double) -> Point {
        let x = (point.x - 0.5) * width, y = (point.y - 0.5) * height
        return Point(
            x: (x * cos(angle) - y * sin(angle)) / width + 0.5,
            y: (x * sin(angle) + y * cos(angle)) / height + 0.5
        )
    }

    /// Enlarges the middle and leaves the corners where they are.
    private func fisheye(_ point: Point, strength: Double) -> Point {
        let w = width * (crop?.width ?? 1), h = height * (crop?.height ?? 1)
        let x = point.x - 0.5, y = point.y - 0.5
        let r = hypot(x * w, y * h) / (hypot(w, h) / 2)
        let scale = 1 - strength * (1 - r * r)
        return Point(x: 0.5 + x * scale, y: 0.5 + y * scale)
    }
}
