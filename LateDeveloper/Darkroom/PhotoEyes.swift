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
        guard let result = try? await Self.runnable(CalculateImageAestheticsScoresRequest()).perform(on: image) else {
            return Glance(score: nil, isDocument: false)
        }
        return Glance(score: Double(result.overallScore), isDocument: result.isUtility)
    }

    /// Fails if faces or people can't be looked for, because the rules must know about them.
    func scene(in image: CGImage) async throws -> SceneFacts {
        var humans = DetectHumanRectanglesRequest()
        humans.upperBodyOnly = false
        let faces = try await Self.runnable(DetectFaceRectanglesRequest()).perform(on: image).map { Self.box($0.boundingBox) }
        let people = try await Self.runnable(humans).perform(on: image).map { Self.box($0.boundingBox) }

        // A horizon or a subject is nice to have.
        let horizon: HorizonObservation? = try? await Self.runnable(DetectHorizonRequest()).perform(on: image)
        let salient: SaliencyImageObservation? = try? await Self.runnable(GenerateObjectnessBasedSaliencyImageRequest()).perform(on: image)
        let subject = salient?.salientObjects.max { $0.confidence < $1.confidence }.map { Self.box($0.boundingBox) }

        return SceneFacts(
            width: Double(image.width), height: Double(image.height),
            horizon: horizon.map { Self.lean($0) },
            subject: subject.flatMap { $0.width * $0.height < 0.7 ? $0 : nil },
            people: people, faces: faces
        )
    }

    /// Some requests insist on the Neural Engine, which a virtual machine such as CI's doesn't have. They do without if told to.
    private static func runnable<Request: VisionRequest>(_ request: Request) -> Request {
        if hasNeuralEngine { return request }
        var request = request
        for (stage, devices) in request.supportedComputeStageDevices {
            if let cpu = devices.first(where: { if case .cpu = $0 { true } else { false } }) { request.setComputeDevice(cpu, for: stage) }
        }
        return request
    }

    private static let hasNeuralEngine = MLComputeDevice.allComputeDevices.contains { if case .neuralEngine = $0 { true } else { false } }

    /// Degrees clockwise. Vision counts the other way.
    private static func lean(_ horizon: HorizonObservation) -> Double {
        -horizon.angle.converted(to: .degrees).value
    }

    /// Vision has its origin at the bottom left, the rules at the top left.
    private static func box(_ rect: NormalizedRect) -> Box {
        let rect = rect.cgRect
        return Box(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }
}
