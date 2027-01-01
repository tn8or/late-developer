import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import Rules
import Vision

struct Glance: Equatable, Sendable {
    /// Nil if the photo could not be scored.
    var score: Double?
    /// Receipts, notes and the like.
    var isDocument: Bool
}

/// What it takes to choose between the photos of a series. Only kept while choosing.
struct CloserLook: Equatable, Sendable {
    /// Apple's description of the picture. Alike pictures have nearly the same numbers.
    var description: [Float]?
    /// How well each face came out, from 0 to 1. Not whose it is.
    var faces: [Double] = []
}

protocol PhotoEyes: Sendable {
    /// A quick look, once for every photo in the library.
    func glance(at image: CGImage) async -> Glance
    /// For the photos in a series that has been found.
    func closerLook(at image: CGImage) async -> CloserLook
    /// A closer look at a photo that is about to be developed. Where the faces are is used there and then, and never stored.
    func scene(in image: CGImage) async throws -> SceneFacts
    /// How near everything is. Nil if it can't be told.
    func depth(in image: CGImage) async -> Depth?
}

struct VisionEyes: PhotoEyes {
    func glance(at image: CGImage) async -> Glance {
        guard let result = try? await CalculateImageAestheticsScoresRequest().runnable.perform(on: image) else {
            return Glance(score: nil, isDocument: false)
        }
        return Glance(score: Double(result.overallScore), isDocument: result.isUtility)
    }

    func closerLook(at image: CGImage) async -> CloserLook {
        let print: FeaturePrintObservation? = try? await GenerateImageFeaturePrintRequest().runnable.perform(on: image)
        let faces: [FaceObservation]? = try? await DetectFaceCaptureQualityRequest().runnable.perform(on: image)
        return CloserLook(
            description: print.flatMap { $0.elementType == .float ? $0.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } : nil },
            // Very small ones are strangers in the background.
            faces: (faces ?? []).filter { $0.boundingBox.height >= 0.05 }.map { Double($0.captureQuality?.score ?? 0) }
        )
    }

    /// Fails if faces or people can't be looked for, because the rules must know about them.
    func scene(in image: CGImage) async throws -> SceneFacts {
        // The newest way of finding faces and people runs on the Neural Engine only.
        let faceFinder = hasNeuralEngine ? DetectFaceRectanglesRequest() : DetectFaceRectanglesRequest(.revision3)
        let faces = try await faceFinder.runnable.perform(on: image).map { Self.box($0.boundingBox) }
        var people = try await Self.people(in: image)
        var animals = (try? await Self.animals(in: image)) ?? []
        // Then closer at each corner, for those in the background who are too small to be seen at first.
        for corner in Self.corners {
            guard let part = image.cropping(to: Self.pixels(corner, in: image)) else { continue }
            Self.add((try? await Self.people(in: part)) ?? [], from: corner, to: &people)
            Self.add((try? await Self.animals(in: part)) ?? [], from: corner, to: &animals)
        }
        // And closer still for people, because nobody may be cut.
        let known = people.count
        for tile in Self.tiles {
            guard let part = image.cropping(to: Self.pixels(tile, in: image)) else { continue }
            Self.add((try? await Self.people(in: part)) ?? [], from: tile, to: &people)
        }
        // An arm at the edge that takes this much looking for shouldn't be cut further, but isn't worth a crop to be rid of.
        let slivers = people[known...].filter(Self.isAtTheEdge)
        people = people[..<known] + people[known...].filter { !Self.isAtTheEdge($0) }

        // A horizon or a subject is nice to have.
        let horizon: HorizonObservation? = try? await DetectHorizonRequest().runnable.perform(on: image)
        let salient: SaliencyImageObservation? = try? await GenerateObjectnessBasedSaliencyImageRequest().runnable.perform(on: image)
        // What stands in the foreground can be anything, with its tail, its flag and its hat.
        let foreground: InstanceMaskObservation? = try? await GenerateForegroundInstanceMaskRequest().runnable.perform(on: image)
        let standing = foreground.map(Self.boxes) ?? []
        let found = Self.subject(
            animals: animals, foreground: standing,
            salient: (salient?.salientObjects ?? []).sorted { $0.confidence > $1.confidence }.map { Self.box($0.boundingBox) }
        )

        let picture = try? Picture(image)
        let upright = picture.flatMap(Level.of)
        return SceneFacts(
            width: Double(image.width), height: Double(image.height),
            horizon: horizon.flatMap { Self.trusted(horizon: Self.lean($0), upright: upright, hasFaces: !faces.isEmpty) },
            subject: found.subject, people: people, faces: faces, upright: upright,
            pair: people.isEmpty && faces.isEmpty && horizon == nil && upright == nil
                ? Self.pair(standing, animals: animals, shape: Double(image.width) / Double(image.height)) : nil,
            things: animals,
            clutter: found.clutter + slivers + (picture.map(Standouts.of) ?? []),
            metres: await Self.metres(of: found.subject, people: people, others: animals + standing, in: image),
            isExact: !standing.isEmpty
        )
    }

    private static func people(in image: CGImage) async throws -> [Box] {
        var request = hasNeuralEngine ? DetectHumanRectanglesRequest() : DetectHumanRectanglesRequest(.revision2)
        request.upperBodyOnly = false
        return try await request.runnable.perform(on: image).map { box($0.boundingBox) }
    }

    /// Only cats and dogs.
    private static func animals(in image: CGImage) async throws -> [Box] {
        try await RecognizeAnimalsRequest().runnable.perform(on: image).map { box($0.boundingBox) }
    }

    /// Two thirds of the photo each way, so they overlap.
    static let corners = [0, 1.0 / 3].flatMap { y in [0, 1.0 / 3].map { x in Box(x: x, y: y, width: 2.0 / 3, height: 2.0 / 3) } }

    /// Half of the photo each way, so they overlap by half.
    static let tiles = [0, 0.25, 0.5].flatMap { y in [0, 0.25, 0.5].map { x in Box(x: x, y: y, width: 0.5, height: 0.5) } }

    /// Whether the edge of the photo cuts it, by the same measure as `Cropper`.
    static func isAtTheEdge(_ box: Box) -> Bool {
        box.x <= 0.005 || box.y <= 0.005 || box.x + box.width >= 0.995 || box.y + box.height >= 0.995
    }

    private static func pixels(_ part: Box, in image: CGImage) -> CGRect {
        let width = Double(image.width), height = Double(image.height)
        return CGRect(x: part.x * width, y: part.y * height, width: part.width * width, height: part.height * height)
    }

    /// Adds what was found in a part of the photo, except those who are already there or are cut off by an edge of the part
    /// that isn't also an edge of the photo.
    static func add(_ boxes: [Box], from part: Box, to found: inout [Box]) {
        for box in boxes {
            let isCutAside = (part.x > 0.01 && box.x < 0.02) || (part.x + part.width < 0.99 && box.x + box.width > 0.98)
            let isCutAcross = (part.y > 0.01 && box.y < 0.02) || (part.y + part.height < 0.99 && box.y + box.height > 0.98)
            if isCutAside || isCutAcross { continue }
            let placed = Box(
                x: part.x + box.x * part.width, y: part.y + box.y * part.height,
                width: box.width * part.width, height: box.height * part.height
            )
            if found.allSatisfy({ sharedPart($0, placed) <= 0.3 }) { found.append(placed) }
        }
    }

    private static func sharedPart(_ a: Box, _ b: Box) -> Double {
        let width = min(a.x + a.width, b.x + b.width) - max(a.x, b.x)
        let height = min(a.y + a.height, b.y + b.height) - max(a.y, b.y)
        let shared = max(width, 0) * max(height, 0)
        return shared / (a.width * a.height + b.width * b.height - shared)
    }

    /// The animals and everything in the foreground if there is anything, and otherwise what is most salient, which comes first.
    /// The rest is clutter. If they nearly fill the photo there is no subject to come closer to.
    static func subject(animals: [Box], foreground: [Box], salient: [Box]) -> (subject: Box?, clutter: [Box]) {
        let standing = animals + foreground
        // What nearly fills the photo is the photo itself.
        func isPart(_ box: Box) -> Bool { box.width * box.height < 0.7 }
        let others = salient.filter(isPart)
        guard let first = standing.first else {
            let subject = salient.first.flatMap { isPart($0) ? $0 : nil }
            return (subject, others.filter { $0 != subject })
        }
        let all = standing.dropFirst().reduce(first) { one, other in
            let x = min(one.x, other.x), y = min(one.y, other.y)
            return Box(
                x: x, y: y, width: max(one.x + one.width, other.x + other.width) - x,
                height: max(one.y + one.height, other.y + other.height) - y
            )
        }
        // What is salient is often the subject itself once more, with a slightly different box.
        return isPart(all) ? (all, others.filter { box in !([all] + standing).contains { sharedPart($0, box) > 0.5 } }) : (nil, foreground + others)
    }

    /// Degrees clockwise by the line under two animals and the one over them. Nil unless there are just the two, about as tall,
    /// and the lines nearly agree. Otherwise one is small, lies down or is further away, and they aren't meant to be level.
    static func pair(_ foreground: [Box], animals: [Box], shape: Double) -> Double? {
        guard foreground.count == 2, foreground.allSatisfy({ thing in animals.contains { sharedPart(thing, $0) > 0.3 } }) else { return nil }
        let (left, right) = foreground[0].x < foreground[1].x ? (foreground[0], foreground[1]) : (foreground[1], foreground[0])
        guard min(left.height, right.height) >= 0.8 * max(left.height, right.height) else { return nil }
        let across = (right.x + right.width / 2 - left.x - left.width / 2) * shape
        func lean(_ down: Double) -> Double { atan2(down, across) * 180 / .pi }
        let over = lean(right.y - left.y), under = lean(right.y + right.height - left.y - left.height)
        return abs(over - under) <= 2 && abs(over + under) / 2 <= 8 ? (over + under) / 2 : nil
    }

    /// The box around each thing in the foreground.
    private static func boxes(_ foreground: InstanceMaskObservation) -> [Box] {
        foreground.allInstances.compactMap { instance in
            (try? foreground.generateMask(for: IndexSet(integer: instance))).flatMap { box(around: $0) }
        }
    }

    /// The box around what is lit in a mask, which has its origin at the top left.
    static func box(around mask: CVPixelBuffer) -> Box? {
        let format = CVPixelBufferGetPixelFormatType(mask)
        guard format == kCVPixelFormatType_OneComponent32Float || format == kCVPixelFormatType_OneComponent8,
              CVPixelBufferLockBaseAddress(mask, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
        var left = width, right = -1, top = height, bottom = -1
        for y in 0..<height {
            let row = start + y * CVPixelBufferGetBytesPerRow(mask)
            for x in 0..<width {
                let isLit = format == kCVPixelFormatType_OneComponent8
                    ? row.load(fromByteOffset: x, as: UInt8.self) > 0 : row.load(fromByteOffset: x * 4, as: Float.self) > 0.5
                if isLit {
                    left = min(left, x)
                    right = max(right, x)
                    top = min(top, y)
                    bottom = max(bottom, y)
                }
            }
        }
        if right < 0 { return nil }
        return Box(
            x: Double(left) / Double(width), y: Double(top) / Double(height),
            width: Double(right + 1 - left) / Double(width), height: Double(bottom + 1 - top) / Double(height)
        )
    }

    /// Vision sees a horizon in a bed or a drawing too, and is just as sure of it. The ones that leaned more than 5 degrees
    /// were wrong in every photo we tried, so those need posts or walls to back them up. `Cropper` checks that they agree.
    /// With faces it takes less. It may just be a painting that runs away from the camera, and people who sit up straight would
    /// end up crooked. Of the photos we judged, those up to 3.25 degrees were better turned and those from 4.1 were worse.
    /// Heads can't settle it, because people tilt them about as much.
    static func trusted(horizon: Double, upright: Double?, hasFaces: Bool) -> Double? {
        upright != nil || abs(horizon) <= (hasFaces ? 3.5 : 5) ? horizon : nil
    }

    func depth(in image: CGImage) async -> Depth? { seenDepth(in: image) }

    /// About how long the subject is, going by the largest in it.
    private static func metres(of subject: Box?, people: [Box], others: [Box], in image: CGImage) async -> Double? {
        guard let subject else { return nil }
        let largest = (people.isEmpty ? others : people).max { $0.width * $0.height < $1.width * $1.height } ?? subject
        var known: Double? = BigThings.person
        if people.isEmpty {
            var request = ClassifyImageRequest()
            request.regionOfInterest = NormalizedRect(x: largest.x, y: 1 - largest.y - largest.height, width: largest.width, height: largest.height)
            let names = try? await request.runnable.perform(on: image)
            known = BigThings.metres((names ?? []).map { ($0.identifier, $0.confidence) })
        }
        return BigThings.metres(across: subject, largest: largest, metres: known, shape: Double(image.width) / Double(image.height))
    }

    /// Degrees clockwise, which is also how Vision counts here, although its boxes have their origin at the bottom left.
    private static func lean(_ horizon: HorizonObservation) -> Double {
        horizon.angle.converted(to: .degrees).value
    }

    /// Vision has its origin at the bottom left, the rules at the top left.
    private static func box(_ rect: NormalizedRect) -> Box {
        let rect = rect.cgRect
        return Box(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }
}

/// Every iPhone the app runs on has one, and so does every Mac with Apple silicon.
/// A virtual Mac doesn't, and neither does a simulator on one.
let hasNeuralEngine = MLComputeDevice.allComputeDevices.contains { if case .neuralEngine = $0 { true } else { false } }

private extension VisionRequest {
    /// Without a Neural Engine some requests ask for it anyway and fail or never answer. They get the processor instead.
    var runnable: Self {
        if hasNeuralEngine { return self }
        var request = self
        for (stage, devices) in supportedComputeStageDevices {
            if let processor = devices.first(where: { if case .cpu = $0 { true } else { false } }) {
                request.setComputeDevice(processor, for: stage)
            }
        }
        return request
    }
}
