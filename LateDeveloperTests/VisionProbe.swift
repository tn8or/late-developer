import CoreML
import Testing
import Vision
@testable import LateDeveloper

/// Temporary: which request needs the Neural Engine, and does another revision do without?
struct VisionProbe {
    @Test func probe() async throws {
        let context = try #require(CGContext(data: nil, width: 600, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(context.makeImage())
        print("➜ devices \(MLComputeDevice.allComputeDevices)")
        func attempt<R: ImageProcessingRequest>(_ name: String, _ request: R) async {
            print("➜ \(name) \(request.descriptor) supports \(request.supportedComputeStageDevices)")
            do { _ = try await request.perform(on: image); print("➜ \(name) plain: works") } catch { print("➜ \(name) plain: \("\(error)".prefix(90))") }
            var cpu = request
            for (stage, devices) in request.supportedComputeStageDevices {
                if let device = devices.first(where: { if case .cpu = $0 { true } else { false } }) { cpu.setComputeDevice(device, for: stage) }
            }
            do { _ = try await cpu.perform(on: image); print("➜ \(name) cpu: works") } catch { print("➜ \(name) cpu: \("\(error)".prefix(90))") }
        }
        await attempt("aesthetics", CalculateImageAestheticsScoresRequest())
        for revision in DetectFaceRectanglesRequest.supportedRevisions { await attempt("face", DetectFaceRectanglesRequest(revision)) }
        for revision in DetectHumanRectanglesRequest.supportedRevisions { await attempt("human", DetectHumanRectanglesRequest(revision)) }
        await attempt("horizon", DetectHorizonRequest())
        await attempt("saliency", GenerateObjectnessBasedSaliencyImageRequest())
    }
}
