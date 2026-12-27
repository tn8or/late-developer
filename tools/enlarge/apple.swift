// Enlarges every PNG in a folder four times with Apple's own super resolution. Used by enlarge.py.
//
//     swift apple.swift IN OUT
import CoreImage
import Foundation
import VideoToolbox

guard #available(macOS 26.0, *) else { fatalError("Needs macOS 26") }
let folders = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard folders.count == 2 else { fatalError("swift apple.swift IN OUT") }
guard VTSuperResolutionScalerConfiguration.isSupported else { fatalError("This Mac doesn't support it") }
print("  Apple scale factors:", VTSuperResolutionScalerConfiguration.supportedScaleFactors)

let context = CIContext()
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func buffer(_ width: Int, _ height: Int, _ attributes: [String: any Sendable]) -> CVPixelBuffer {
    var made: CVPixelBuffer?
    let format = (attributes[kCVPixelBufferPixelFormatTypeKey as String] as? NSNumber)?.uint32Value
        ?? (attributes[kCVPixelBufferPixelFormatTypeKey as String] as? [NSNumber])?.first?.uint32Value
        ?? kCVPixelFormatType_64RGBAHalf
    CVPixelBufferCreate(nil, width, height, format, attributes as CFDictionary, &made)
    guard let made else { fatalError("No pixel buffer") }
    return made
}

for file in try FileManager.default.contentsOfDirectory(at: folders[0], includingPropertiesForKeys: nil) where file.pathExtension == "png" {
    guard let picture = CIImage(contentsOf: file) else { continue }
    let width = Int(picture.extent.width), height = Int(picture.extent.height)
    guard let configuration = VTSuperResolutionScalerConfiguration(
        frameWidth: width, frameHeight: height, scaleFactor: 4, inputType: .image,
        usePrecomputedFlow: false, qualityPrioritization: .normal, revision: VTSuperResolutionScalerConfiguration.defaultRevision
    ) else { fatalError("Not possible for \(width) x \(height)") }
    if configuration.configurationModelStatus != .ready {
        print("  Apple's model is being fetched")
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            configuration.downloadConfigurationModel { problem in
                if let problem { done.resume(throwing: problem) } else { done.resume() }
            }
        }
    }
    let source = buffer(width, height, configuration.sourcePixelBufferAttributes)
    let result = buffer(width * 4, height * 4, configuration.destinationPixelBufferAttributes)
    context.render(picture, to: source, bounds: picture.extent, colorSpace: space)
    let processor = VTFrameProcessor()
    try processor.startSession(configuration: configuration)
    guard let given = VTFrameProcessorFrame(buffer: source, presentationTimeStamp: .zero),
          let made = VTFrameProcessorFrame(buffer: result, presentationTimeStamp: .zero),
          let parameters = VTSuperResolutionScalerParameters(
              sourceFrame: given, previousFrame: nil, previousOutputFrame: nil, opticalFlow: nil,
              submissionMode: .random, destinationFrame: made
          )
    else { fatalError("No parameters") }
    // The version without a completion handler hands the frame back in a sequence and leaves the buffer black.
    try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
        processor.process(parameters: parameters) { _, problem in
            if let problem { done.resume(throwing: problem) } else { done.resume() }
        }
    }
    processor.endSession()
    try context.writePNGRepresentation(
        of: CIImage(cvPixelBuffer: result), to: folders[1].appendingPathComponent(file.lastPathComponent), format: .RGBA8, colorSpace: space
    )
}
