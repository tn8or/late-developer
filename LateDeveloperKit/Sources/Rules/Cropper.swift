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
    /// About how long the subject is in real life, if it is something big.
    public var metres: Double?

    public init(width: Double, height: Double, horizon: Double? = nil, subject: Box? = nil, people: [Box] = [], faces: [Box] = [], metres: Double? = nil) {
        self.width = width
        self.height = height
        self.horizon = horizon
        self.subject = subject
        self.people = people
        self.faces = faces
        self.metres = metres
    }
}

public enum Cropper {
    private static let edge = 0.005
    private static let sizes = 12
    private static let places = 16

    /// Nil leaves the photo as it is. The shape is always kept.
    public static func choose(_ scene: SceneFacts) -> Crop? {
        let horizon = scene.horizon ?? 0
        if (Proposals.straightenMin...Proposals.straightenMax).contains(abs(horizon)) {
            let lean = (horizon * 100 + 0.5).rounded(.down) / 100
            if let level = best(scene, angle: -lean) { return level }
        }
        // Levelling that would cost too much, or cut someone, is dropped, and a plain crop tried.
        return best(scene, angle: 0)
    }

    private static func best(_ scene: SceneFacts, angle: Double) -> Crop? {
        let geometry = Geometry(
            width: scene.width, height: scene.height, crop: Crop(x: 0, y: 0, width: 1, height: 1, angle: angle), touch: nil
        )
        // Someone already cut by the edge may be left out, but not cut further.
        func isWhole(_ box: Box) -> Bool { box.x > edge && box.y > edge && box.right < 1 - edge && box.bottom < 1 - edge }
        let everyone = scene.people + scene.faces
        let subject = scene.subject.map(geometry.turned)
        let keep = everyone.filter(isWhole).map(geometry.turned) + [subject].compactMap { $0 }
        let cut = everyone.filter { !isWhole($0) }.map(geometry.turned)
        let strangers = cut.filter { subject?.overlaps($0) != true }

        func allowed(_ frame: Box) -> Bool {
            if angle != 0, !geometry.isInsidePhoto(frame) { return false }
            return isWholeFrame(frame)
                || keep.allSatisfy(frame.contains) && cut.allSatisfy { frame.contains($0) || !frame.overlaps($0) }
        }

        func score(_ frame: Box) -> Double {
            var score = -0.25 * (1 - frame.area)
            if let subject {
                score += 0.8 * min(subject.area / frame.area, 0.12) / 0.12
                score += 0.3 * placement(of: subject, in: frame)
            }
            if !strangers.isEmpty { score += 0.3 * Double(strangers.count { !frame.overlaps($0) }) / Double(strangers.count) }
            return score
        }

        let largest = largestScale(scene, angle: angle)
        let smallest = Proposals.cropMinArea.squareRoot() + 0.0005
        if largest < smallest { return nil }
        let start = Box(x: (1 - largest) / 2, y: (1 - largest) / 2, width: largest, height: largest)
        if !allowed(start) { return nil }

        var chosen = start
        var chosenScore = score(start) + Proposals.cropMinGain
        for step in 0...sizes {
            let scale = largest + (smallest - largest) * Double(step) / Double(sizes)
            for row in 0...places {
                for column in 0...places {
                    let frame = Box(
                        x: (1 - scale) * Double(column) / Double(places), y: (1 - scale) * Double(row) / Double(places),
                        width: scale, height: scale
                    )
                    if !allowed(frame) { continue }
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
