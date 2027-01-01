import Testing
@testable import Rules

struct StraightenedTests {
    /// Sky over grass, leaning 4 degrees clockwise, with a thin red line along the edges.
    private let leaning = Picture(width: 400, height: 300, rgba: (0..<300).flatMap { y in
        (0..<400).flatMap { x -> [UInt8] in
            if x == 0 || y == 0 || x == 399 || y == 299 { return [250, 0, 0, 255] }
            return Double(y) - 150 > (Double(x) - 200) * 0.0699 ? [150, 180, 120, 255] : [200, 220, 250, 255]
        }
    })

    @Test func turnedCroppedAndBlurredAtOnceIsStraightAndFillsTheFrame() throws {
        let subject = Box(x: 0.4, y: 0.4, width: 0.2, height: 0.3)
        let crop = try #require(Cropper.choose(SceneFacts(width: 400, height: 300, horizon: 4, subject: subject)))
        #expect(crop.angle == -4 && crop.width < 1)
        // Near in the middle, far away around it.
        let depth = Depth(width: 4, height: 4, near: (0..<16).map { [5, 6, 9, 10].contains($0) ? 1 : 0.1 })
        let recipe = Recipe(balance: .none, style: .none, crop: crop, touch: Touch(kind: .bokeh, strength: 0.01, focus: 1))
        let result = Renderer(leaning, recipe, depth: depth).picture()
        #expect(result.rgba != Renderer(leaning, Recipe(balance: .none, style: .none, crop: crop)).picture().rgba, "it is blurred")

        // Nothing from outside the photo, where the edge would be repeated.
        let pixels = stride(from: 0, to: result.rgba.count, by: 4)
        #expect(!pixels.contains { result.rgba[$0 + 1] < 100 })
        // The horizon is as high on the left as on the right.
        func horizon(_ x: Int) -> Int? { (0..<result.height).first { result.rgba[($0 * result.width + x) * 4 + 2] < 185 } }
        let left = try #require(horizon(5)), right = try #require(horizon(result.width - 6))
        #expect(abs(left - right) <= 2)
    }

    @Test func aPhotoTurnedForTwoAnimalsComesCloserToo() throws {
        var scene = SceneFacts(
            width: 4000, height: 3000, subject: Box(x: 0.06, y: 0.2, width: 0.72, height: 0.56), upright: 4.2, isExact: true
        )
        let level = SceneFacts(width: 4000, height: 3000, subject: Box(x: 0.055, y: 0.215, width: 0.72, height: 0.55), isExact: true)
        let turned = try #require(Cropper.choose(scene, turned: level))
        scene.pair = 4.2
        let closer = try #require(Cropper.choose(scene, turned: level))
        #expect(turned.angle == -4.2 && closer.angle == -4.2)
        #expect(turned.width > 0.9 && closer.width < 0.8, "\(turned.width) \(closer.width)")
        let frame = Box(x: closer.x, y: closer.y, width: closer.width, height: closer.height)
        #expect(frame.contains(try #require(level.subject)))
        scene.upright = nil
        #expect(Cropper.choose(scene)?.angle == 0, "only when it is seen from above")
    }
}
