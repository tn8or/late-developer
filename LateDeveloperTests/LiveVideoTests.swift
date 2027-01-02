import AVFoundation
import CoreGraphics
import Foundation
import Rules
import Testing
@testable import LateDeveloper

/// A second of video as an iPhone held upright would write it: stored on its side, with sound, and a mark at 0.5 seconds.
/// Upright it is 240 by 320, red in the upper half and blue in the lower.
/// Newer iPhones add tracks of their own kind, which are written as ordinary video here and renamed.
func makeLiveVideo(identifier: String, extraTracks: Int = 0, areOn: Bool = false) async throws -> URL {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
    let writer = try AVAssetWriter(outputURL: file, fileType: .mov)
    let name = AVMutableMetadataItem()
    name.identifier = .quickTimeMetadataContentIdentifier
    name.dataType = kCMMetadataBaseDataType_UTF8 as String
    name.value = identifier as NSString
    writer.metadata = [name]

    let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240,
    ])
    video.transform = CGAffineTransform(rotationAngle: .pi / 2).translatedBy(x: 0, y: -240)
    let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 240,
    ])
    let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
    ])
    var note: CMFormatDescription?
    CMMetadataFormatDescriptionCreateWithMetadataSpecifications(allocator: nil, metadataType: kCMMetadataFormatType_Boxed, metadataSpecifications: [[
        kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier: "mdta/com.apple.quicktime.still-image-time",
        kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType: kCMMetadataBaseDataType_SInt8,
    ] as [CFString: Any]] as CFArray, formatDescriptionOut: &note)
    let marks = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: note)
    let marker = AVAssetWriterInputMetadataAdaptor(assetWriterInput: marks)
    for input in [video, sound, marks] { writer.add(input) }
    let extra = (0..<extraTracks).map { _ in
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240,
        ])
        input.transform = video.transform
        input.marksOutputTrackAsEnabled = areOn
        writer.add(input)
        return (input: input, frames: AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input))
    }
    #expect(writer.startWriting())
    writer.startSession(atSourceTime: .zero)

    let mark = AVMutableMetadataItem()
    mark.identifier = AVMetadataIdentifier("mdta/com.apple.quicktime.still-image-time")
    mark.dataType = kCMMetadataBaseDataType_SInt8 as String
    mark.value = 0 as NSNumber
    marker.append(AVTimedMetadataGroup(items: [mark], timeRange: CMTimeRange(
        start: CMTime(value: 300, timescale: 600), duration: CMTime(value: 1, timescale: 600))))
    marks.markAsFinished()

    let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44_100, channels: 1, interleaved: true))
    var block: CMBlockBuffer?
    let length = 44_100 * 2
    CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil, customBlockSource: nil,
        offsetToData: 0, dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
    CMBlockBufferFillDataBytes(with: 0x11, blockBuffer: block!, offsetIntoDestination: 0, dataLength: length)
    var samples: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: block!, formatDescription: format.formatDescription, sampleCount: 44_100,
        presentationTimeStamp: .zero, packetDescriptions: nil, sampleBufferOut: &samples)
    while !sound.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
    #expect(sound.append(samples!))
    sound.markAsFinished()

    for number in 0..<30 {
        while !video.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, frames.pixelBufferPool!, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        let bytes = CVPixelBufferGetBaseAddress(buffer!)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(buffer!)
        for y in 0..<240 {
            for x in 0..<320 {
                let isUpper = x < 160   // the left of the stored picture is the top of the upright one
                bytes[y * row + x * 4] = isUpper ? 30 : 200
                bytes[y * row + x * 4 + 1] = 30
                bytes[y * row + x * 4 + 2] = isUpper ? 200 : 30
                bytes[y * row + x * 4 + 3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        #expect(frames.append(buffer!, withPresentationTime: CMTime(value: Int64(number), timescale: 30)))
        for track in extra {
            while !track.input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            #expect(track.frames.append(buffer!, withPresentationTime: CMTime(value: Int64(number), timescale: 30)))
        }
    }
    video.markAsFinished()
    for track in extra { track.input.markAsFinished() }
    await writer.finishWriting()
    #expect(writer.status == .completed, "\(String(describing: writer.error))")
    if extraTracks == 0 { return file }
    var movie = try Data(contentsOf: file), from = movie.startIndex, isFirst = true
    while let found = movie.range(of: Data("mhlrvide".utf8), in: from..<movie.endIndex) {
        if !isFirst { movie.replaceSubrange(found, with: Data("mhlrauxv".utf8)) }
        isFirst = false
        from = found.upperBound
    }
    try movie.write(to: file)
    return file
}

/// Among the darkroom's tests, since they run one at a time: pictures and videos are written by the same HEVC codec.
extension DarkroomTests {
    @Test func theVideoIsDevelopedLikeThePhotoAndKeepsItsSound() async throws {
        let original = try await makeLiveVideo(identifier: "together")
        let copy = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        // The upper three quarters.
        let recipe = Recipe(balance: .none, style: .none, crop: Crop(x: 0, y: 0, width: 1, height: 0.75, angle: 0))
        try await LiveVideo.develop(original, recipe, to: copy)

        let video = AVURLAsset(url: copy)
        #expect(abs(try await video.load(.duration).seconds - 1) < 0.1)
        let names = AVMetadataItem.metadataItems(from: try await video.load(.metadata), filteredByIdentifier: .quickTimeMetadataContentIdentifier)
        #expect(try await names.first?.load(.stringValue) == "together")
        #expect(try await video.loadTracks(withMediaType: .audio).count == 1)
        #expect(try await video.loadTracks(withMediaType: .metadata).count == 1)
        #expect(await stillTime(in: video) == 0.5)

        let reader = AVAssetImageGenerator(asset: video)
        reader.appliesPreferredTrackTransform = true
        let frame = try Picture(await reader.image(at: CMTime(value: 1, timescale: 2)).image)
        #expect(frame.width == 240 && frame.height == 240)
        func colour(_ y: Int) -> [UInt8] { Array(frame.rgba[(y * 240 + 120) * 4..<(y * 240 + 120) * 4 + 3]) }
        #expect(colour(80)[0] > 150 && colour(80)[2] < 90, "red above: \(colour(80))")
        #expect(colour(220)[2] > 150 && colour(220)[0] < 90, "blue below: \(colour(220))")
    }

    @Test func theVideoMarksTheMomentThatWasUsedInsteadOfThePhoto() async throws {
        let copy = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        try await LiveVideo.develop(try await makeLiveVideo(identifier: "together"), Recipe(balance: .none, style: .none, moment: 0.25), to: copy)
        let video = AVURLAsset(url: copy)
        #expect(await stillTime(in: video) == 0.25)
        #expect(try await video.loadTracks(withMediaType: .metadata).count == 1, "only one mark")
        #expect(try await video.loadTracks(withMediaType: .audio).count == 1)
        #expect(abs(try await video.load(.duration).seconds - 1) < 0.1)
    }

    /// Seen on GitHub's Macs: the reader kept every track waiting and never answered.
    @Test(.timeLimit(.minutes(1))) func aVideoThatNeverAnswersIsGivenUp() async throws {
        let video = AVURLAsset(url: try await makeLiveVideo(identifier: "stuck"))
        let copy = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        let reader = try AVAssetReader(asset: video), writer = try AVAssetWriter(outputURL: copy, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240,
        ])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let never = DispatchSemaphore(value: 0)
        defer { never.signal() }   // so the thread ends with the test
        #expect(await !LiveVideo.transfer([(input, { never.wait(); return nil })], from: reader, to: writer, patience: .seconds(1)))
    }
}
