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
        var humans = hasNeuralEngine ? DetectHumanRectanglesRequest() : DetectHumanRectanglesRequest(.revision2)
        humans.upperBodyOnly = false
        let faceFinder = hasNeuralEngine ? DetectFaceRectanglesRequest() : DetectFaceRectanglesRequest(.revision3)
        let faces = try await faceFinder.runnable.perform(on: image).map { Self.box($0.boundingBox) }
        let people = try await humans.runnable.perform(on: image).map { Self.box($0.boundingBox) }

        // A horizon or a subject is nice to have.
        let horizon: HorizonObservation? = try? await DetectHorizonRequest().runnable.perform(on: image)
        let salient: SaliencyImageObservation? = try? await GenerateObjectnessBasedSaliencyImageRequest().runnable.perform(on: image)
        let subject = salient?.salientObjects.max { $0.confidence < $1.confidence }.map { Self.box($0.boundingBox) }

        return SceneFacts(
            width: Double(image.width), height: Double(image.height),
            horizon: horizon.map { Self.lean($0) },
            subject: subject.flatMap { $0.width * $0.height < 0.7 ? $0 : nil },
            people: people, faces: faces
        )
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
