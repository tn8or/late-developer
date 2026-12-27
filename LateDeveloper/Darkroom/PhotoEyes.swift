import CoreGraphics
import CoreML
import Foundation
import Rules
import Vision

struct Glance: Equatable, Sendable {
    /// Nil if the photo could not be scored.
    var score: Double?
    /// Receipts, notes and the like.
    var isDocument: Bool
}

protocol PhotoEyes: Sendable {
    /// A quick look, once for every photo in the library.
    func glance(at image: CGImage) async -> Glance
    /// A closer look at a photo that is about to be developed. Where the faces are is used there and then, and never stored.
    func scene(in image: CGImage) async throws -> SceneFacts
}

struct VisionEyes: PhotoEyes {
    func glance(at image: CGImage) async -> Glance {
        guard let result = try? await CalculateImageAestheticsScoresRequest().runnable.perform(on: image) else {
            return Glance(score: nil, isDocument: false)
        }
        return Glance(score: Double(result.overallScore), isDocument: result.isUtility)
    }

    /// Fails if faces or people can't be looked for, because the rules must know about them.
    func scene(in image: CGImage) async throws -> SceneFacts {
        // The newest way of finding faces and people runs on the Neural Engine only.
        var humans = hasNeuralEngine ? DetectHumanRectanglesRequest() : DetectHumanRectanglesRequest(.revision2)
        humans.upperBodyOnly = false
        let faceFinder = hasNeuralEngine ? DetectFaceRectanglesRequest() : DetectFaceRectanglesRequest(.revision3)
        let faces = try await faceFinder.runnable.perform(on: image).map { Self.box($0.boundingBox) }
        let people = try await humans.runnable.perform(on: image).map { Self.box($0.boundingBox) }

        // A horizon or a subject is nice to have.
        let horizon: HorizonObservation? = try? await DetectHorizonRequest().runnable.perform(on: image)
        let salient: SaliencyImageObservation? = try? await GenerateObjectnessBasedSaliencyImageRequest().runnable.perform(on: image)
        // Only finds cats and dogs.
        let animals = (try? await RecognizeAnimalsRequest().runnable.perform(on: image)) ?? []
        let found = Self.subject(
            animals: animals.map { Self.box($0.boundingBox) },
            salient: (salient?.salientObjects ?? []).sorted { $0.confidence > $1.confidence }.map { Self.box($0.boundingBox) }
        )

        return SceneFacts(
            width: Double(image.width), height: Double(image.height),
            horizon: horizon.map { Self.lean($0) },
            subject: found.subject, people: people, faces: faces, things: found.things
        )
    }

    /// All the animals if there are any, and otherwise what stands out the most, which comes first in `salient`.
    /// The rest are things that must not be cut through.
    static func subject(animals: [Box], salient: [Box]) -> (subject: Box?, things: [Box]) {
        // What nearly fills the photo is the photo itself.
        func isPart(_ box: Box) -> Bool { box.width * box.height < 0.7 }
        // Something else that reaches the edge is mostly background, such as a wall or the sea.
        func isWhole(_ box: Box) -> Bool {
            box.x > 0.005 && box.y > 0.005 && box.x + box.width < 0.995 && box.y + box.height < 0.995
        }
        let others = salient.filter { isPart($0) && isWhole($0) }
        guard let first = animals.first else {
            let subject = salient.first.flatMap { isPart($0) ? $0 : nil }
            return (subject, others.filter { $0 != subject })
        }
        let all = animals.dropFirst().reduce(first) { one, other in
            let x = min(one.x, other.x), y = min(one.y, other.y)
            return Box(
                x: x, y: y, width: max(one.x + one.width, other.x + other.width) - x,
                height: max(one.y + one.height, other.y + other.height) - y
            )
        }
        return isPart(all) ? (all, others) : (nil, animals + others)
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
private let hasNeuralEngine = MLComputeDevice.allComputeDevices.contains { if case .neuralEngine = $0 { true } else { false } }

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
