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
        let subject = salient?.salientObjects.max { $0.confidence < $1.confidence }.map { Self.box($0.boundingBox) }

        let box = subject.flatMap { $0.width * $0.height < 0.7 ? $0 : nil }

        return SceneFacts(
            width: Double(image.width), height: Double(image.height),
            horizon: horizon.map { Self.lean($0) },
            subject: box, people: people, faces: faces,
            metres: people.isEmpty ? await metres(of: box, in: image) : BigThings.person
        )
    }

    func depth(in image: CGImage) async -> Depth? { seenDepth(in: image) }

    /// About how long the subject is, if it is something big.
    private func metres(of subject: Box?, in image: CGImage) async -> Double? {
        guard let subject else { return nil }
        var request = ClassifyImageRequest()
        request.regionOfInterest = NormalizedRect(x: subject.x, y: 1 - subject.y - subject.height, width: subject.width, height: subject.height)
        let names = try? await request.runnable.perform(on: image)
        return BigThings.metres((names ?? []).map { ($0.identifier, $0.confidence) })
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
