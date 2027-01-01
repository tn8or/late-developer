import Foundation

public struct Point: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// From 0 to 1, with the origin at the top left.
public struct Box: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    private static let slack = 1e-6

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    var right: Double { x + width }
    var bottom: Double { y + height }
    var area: Double { width * height }

    /// Larger by `share` of itself on every side, or smaller.
    func grown(_ share: Double) -> Box {
        Box(x: x - share * width, y: y - share * height, width: width * (1 + 2 * share), height: height * (1 + 2 * share))
    }

    func within(_ other: Box) -> Box {
        let left = max(x, other.x), top = max(y, other.y)
        return Box(x: left, y: top, width: min(right, other.right) - left, height: min(bottom, other.bottom) - top)
    }

    func contains(_ other: Box) -> Bool {
        other.x >= x - Self.slack && other.y >= y - Self.slack
            && other.right <= right + Self.slack && other.bottom <= bottom + Self.slack
    }

    func overlaps(_ other: Box) -> Bool {
        other.x < right - Self.slack && other.right > x + Self.slack
            && other.y < bottom - Self.slack && other.bottom > y + Self.slack
    }
}

/// What each platform found in a photo.
public struct SceneFacts: Equatable, Sendable {
    public var width: Double
    public var height: Double
    /// Degrees the horizon leans clockwise, if there is one.
    public var horizon: Double?
    public var subject: Box?
    public var people: [Box]
    public var faces: [Box]
    /// Degrees the photo leans clockwise by its posts and walls, if that can be told. See `Level`.
    public var upright: Double?
    /// Degrees two animals side by side lean clockwise, if nothing else in the photo says what is level.
    /// Only good for a photo taken from above, where there is no up. Then it can go in `upright`.
    public var pair: Double?
    /// Animals and the like besides the subject. Never cut, but may be left out. With people around, also those in the subject.
    public var things: [Box]
    /// Whatever else stands out. A photo may cut it to be turned level, but not just to come closer.
    public var clutter: [Box]
    /// About how long the subject is in real life, if it is something big.
    public var metres: Double?
    /// Whether the box around the subject comes from its outline, and so is exact.
    public var isExact: Bool

    public init(
        width: Double, height: Double, horizon: Double? = nil, subject: Box? = nil, people: [Box] = [], faces: [Box] = [],
        upright: Double? = nil, pair: Double? = nil, things: [Box] = [], clutter: [Box] = [], metres: Double? = nil,
        isExact: Bool = false
    ) {
        self.width = width
        self.height = height
        self.horizon = horizon
        self.subject = subject
        self.people = people
        self.faces = faces
        self.upright = upright
        self.pair = pair
        self.things = things
        self.clutter = clutter
        self.metres = metres
        self.isExact = isExact
    }
}

public enum Cropper {
    private static let whole = Box(x: 0, y: 0, width: 1, height: 1)
    private static let edge = 0.005
    /// Of the box, on each side.
    private static let rough = 0.06
    private static let exact = 0.01
    private static let air = 0.08
    /// Of the frame, when the subject takes up as much as it needs.
    private static let filled = 0.5
    /// Degrees.
    private static let clearly = 5.0
    private static let sizes = 12
    private static let places = 16

    /// Degrees the photo leans clockwise and should be turned back, or 0.
    public static func lean(_ scene: SceneFacts) -> Double {
        let horizon = scene.horizon.flatMap { abs($0) <= Proposals.straightenMax ? $0 : nil }
        if let upright = scene.upright {
            guard (Proposals.uprightMin...Proposals.uprightMax).contains(abs(upright)) else { return 0 }
            guard let horizon else { return hundredths(upright) }
            // When the two disagree, one of them is a slope or a leaning wall.
            if abs(horizon - upright) > Proposals.uprightMin { return 0 }
        }
        return horizon.map { abs($0) >= Proposals.straightenMin ? hundredths($0) : 0 } ?? 0
    }

    /// Nil leaves the photo as it is. The shape is always kept. `turned` is the subject and the things as they were found
    /// in the photo once it was turned level, which gives closer boxes than turning the ones from before.
    public static func choose(_ scene: SceneFacts, turned: SceneFacts? = nil) -> Crop? {
        let lean = lean(scene)
        if lean != 0, let level = best(scene, angle: -lean, found: turned) { return level }
        // Levelling that would cost too much, or cut someone, is dropped, and a plain crop tried.
        return best(scene, angle: 0, found: nil)
    }

    private static func best(_ scene: SceneFacts, angle: Double, found: SceneFacts?) -> Crop? {
        let geometry = Geometry(
            width: scene.width, height: scene.height, crop: Crop(x: 0, y: 0, width: 1, height: 1, angle: angle), touch: nil
        )
        // Someone already cut by the edge may be left out, but not cut further.
        func isWhole(_ box: Box) -> Bool { box.x > edge && box.y > edge && box.right < 1 - edge && box.bottom < 1 - edge }
        let bodies = scene.faces.filter { face in !scene.people.contains { $0.overlaps(face) } }.map(body)
        let everyone = scene.people + scene.faces + bodies
        let subject = found.map(\.subject) ?? scene.subject.map(geometry.turned)
        let isLevel = angle == 0
        // A box around a box that is turned is larger than what's in it.
        let things = isLevel ? scene.things : (found?.things ?? scene.things.map(geometry.turned)).map { $0.grown(-rough) }
        let clutter = isLevel ? scene.clutter : scene.clutter.map { geometry.turned($0).grown(-rough) }
        // Some air around everyone, unless that is how the photo was taken.
        // With people around, one box around them all is too large once it is turned, so each of them is kept instead.
        let group = isLevel || everyone.isEmpty ? [subject].compactMap { $0 } : []
        let keep = (everyone.filter(isWhole).map(geometry.turned) + group)
            .map { isLevel ? $0.grown(air).within(whole) : $0 }
        let cut = everyone.filter { !isWhole($0) }.map(geometry.turned)
        let strangers = cut.filter { subject?.overlaps($0) != true }

        func allowed(_ frame: Box, _ keep: [Box]) -> Bool {
            if isWholeFrame(frame) { return true }
            if !isLevel, !geometry.isInsidePhoto(frame) { return false }
            return keep.allSatisfy(frame.contains) && (cut + things).allSatisfy { frame.contains($0) || !frame.overlaps($0) }
        }

        func score(_ frame: Box) -> Double {
            var score = -0.25 * (1 - frame.area)
            if let subject {
                score += 0.5 * log(min(subject.area / frame.area, filled) / filled)
                score += 0.3 * placement(of: subject, in: frame)
            }
            if !strangers.isEmpty { score += 0.3 * Double(strangers.count { !frame.overlaps($0) }) / Double(strangers.count) }
            return score
        }

        let largest = largestScale(scene, angle: angle)
        if largest < Proposals.cropMinArea.squareRoot() + 0.0005 { return nil }
        // A subject that gets lost is worth a closer crop.
        let least = subject.map { min(max(0.15 + $0.area * 15, Proposals.cropMinAreaLost), Proposals.cropMinArea) } ?? Proposals.cropMinArea
        let smallest = least.squareRoot() + 0.0005
        let start = Box(x: (1 - largest) / 2, y: (1 - largest) / 2, width: largest, height: largest)
        // The box around an animal is often only roughly right, and that shouldn't stop a photo that clearly leans from being
        // levelled. When it is exact, going into it would cut an ear or a tail.
        let core = everyone.isEmpty && abs(angle) >= clearly ? subject?.grown(found?.isExact == true ? -exact : -rough) : nil
        if !allowed(start, core.map { [$0] } ?? keep) { return nil }

        // A face or a body may be found without the feet, so coming closer may not take more of the subject than turning does.
        let shown = isLevel || everyone.isEmpty ? nil : subject?.within(start)

        var chosen = start
        // A photo that is turned to suit two animals is turned for the sake of the closer crop, so any gain will do.
        var chosenScore = score(start) + (!isLevel && scene.pair != nil ? 0 : Proposals.cropMinGain)
        for step in 0...sizes {
            let scale = largest + (smallest - largest) * Double(step) / Double(sizes)
            for row in 0...places {
                for column in 0...places {
                    let frame = Box(
                        x: (1 - scale) * Double(column) / Double(places), y: (1 - scale) * Double(row) / Double(places),
                        width: scale, height: scale
                    )
                    if !allowed(frame, keep) { continue }
                    if step > 0, let shown, !frame.contains(shown) { continue }
                    // Turning the photo level may cost some clutter, but coming closer than that may not.
                    if step > 0, clutter.contains(where: { frame.overlaps($0) && !frame.contains($0) }) { continue }
                    let score = score(frame)
                    if score > chosenScore + 1e-9 {
                        chosen = frame
                        chosenScore = score
                    }
                }
            }
        }
        if angle == 0, isWholeFrame(chosen) { return nil }
        return Crop(
            x: chosen.x.toFourDecimals, y: chosen.y.toFourDecimals,
            width: chosen.width.toFourDecimals, height: chosen.height.toFourDecimals, angle: angle
        )
    }

    /// About where the rest of someone is when only the face was found.
    private static func body(_ face: Box) -> Box {
        Box(x: face.x - face.width, y: face.y - face.height / 2, width: 3 * face.width, height: 8 * face.height).within(whole)
    }

    private static func hundredths(_ value: Double) -> Double { (value * 100 + 0.5).rounded(.down) / 100 }

    private static func isWholeFrame(_ frame: Box) -> Bool { frame.width >= 1 - 1e-9 }

    /// How large a frame of the same shape fits inside the photo once it is turned.
    private static func largestScale(_ scene: SceneFacts, angle: Double) -> Double {
        let a = abs(angle) * .pi / 180
        return 1 / (cos(a) + max(scene.width / scene.height, scene.height / scene.width) * sin(a))
    }

    /// 1 when the subject's middle is on a third or in the centre, less the further away it is.
    private static func placement(of subject: Box, in frame: Box) -> Double {
        func off(_ value: Double) -> Double { [1.0 / 3, 0.5, 2.0 / 3].map { abs(value - $0) }.min()! }
        let x = off((subject.x + subject.width / 2 - frame.x) / frame.width)
        let y = off((subject.y + subject.height / 2 - frame.y) / frame.height)
        return 1 - min(1, (x * x + y * y).squareRoot() / 0.25)
    }
}
