import AVFoundation
import CoreImage
import Foundation
import ImageIO
import Photos
import Rules
import Synchronization
import Testing
import VideoToolbox
import UniformTypeIdentifiers
@testable import LateDeveloper

/// A throwaway: which drawn Live Photos stand still when Photos writes them?
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PHOTOS_ALLOWED"] == "1"))
struct StandsStillTrial {
    struct Kind: Sendable {
        var name: String
        var video = (1920, 1440), still = (4032, 3024), turn = 1, seconds = 3.0, sound = 3.0
        var hevc = true, hdr = false, notes = false, start = 0.0
        var recipe = Recipe(balance: .none, style: .none, crop: Crop(x: 0, y: 0, width: 1, height: 0.75, angle: 0))
        var aux = 0, lpcm = false, notesUntil = 100.0
    }

    static func crop(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ angle: Double = 0) -> Recipe {
        Recipe(balance: .none, style: .none, crop: Crop(x: x, y: y, width: w, height: h, angle: angle))
    }

    @Test func all() async throws {
        let whole = Recipe(balance: .none, style: .none)
        var moment = Self.crop(0, 0, 1, 0.75); moment.moment = 1.2
        let (v, t) = ((640, 480), 1.8)
        let kinds: [Kind] = [
            Kind(name: "plain", video: v, seconds: t, sound: t),
            Kind(name: "lpcm", video: v, seconds: t, sound: t, lpcm: true),
            Kind(name: "aux 1", video: v, seconds: t, sound: t, aux: 1),
            Kind(name: "aux 4", video: v, seconds: t, sound: t, aux: 4),
            Kind(name: "notes end early", video: v, seconds: t, sound: t, notes: true, notesUntil: 0.6),
            Kind(name: "aux 4 lpcm notes", video: v, seconds: t, sound: t, notes: true, aux: 4, lpcm: true, notesUntil: 0.6),
            Kind(name: "like the real ones", still: (5712, 4284), seconds: t, sound: t, notes: true, aux: 4, lpcm: true, notesUntil: 0.6),
        ]
        _ = moment; _ = whole
        for kind in kinds {
            let clock = ContinuousClock()
            do {
                let (id, photo) = try await add(kind)
                let original = try Data(contentsOf: photo)
                let made = try Renderer(Picture(file: original), kind.recipe).picture().file(detailsFrom: original, recipe: kind.recipe, quality: 0.9)
                let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".heic")
                try made.write(to: file)
                let problems = Mutex<[String]>([]), start = clock.now
                let edited = try await ApplePhotos().edit([DevelopedPhoto(id: id, file: file, recipe: kind.recipe)], mayDownload: true) { _ in
                } onProblem: { problem in problems.withLock { $0.append(problem) } }
                print("➜ \(kind.name): \(edited.isEmpty ? "FAILED" : "edited") in \(clock.now - start) \(problems.withLock { $0 })")
            } catch { print("➜ \(kind.name): not made, \(error)") }
        }
    }

    /// What gets round it?
    @Test(arguments: ["identity", "silent", "half volume", "own video"]) func rescue(_ way: String) async throws {
        let kind = Kind(name: way, video: (640, 480), seconds: 1.8, sound: 1.8, notes: true, aux: 4, lpcm: true, notesUntil: 0.6)
        let (id, photo) = try await add(kind), asset = try #require(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject)
        nonisolated(unsafe) let input: PHContentEditingInput = try await withCheckedThrowingContinuation { done in
            asset.requestContentEditingInput(with: nil) { input, _ in
                guard let input else { return done.resume(throwing: PhotoLibraryError.unreadable) }
                nonisolated(unsafe) let input2 = input
                done.resume(returning: input2)
            }
        }
        let output = PHContentEditingOutput(contentEditingInput: input)
        output.adjustmentData = PHAdjustmentData(formatIdentifier: "trial", formatVersion: "1", data: Data("x".utf8))
        print("➜ \(way): types \(output.supportedRenderedContentTypes.map(\.identifier))")
        let start = ContinuousClock.now
        var answer = "-"
        if way == "own video" {
            let video = try await ApplePhotos.video(of: id, mayDownload: false)
            try FileManager.default.copyItem(at: photo, to: output.renderedContentURL(for: .heic))
            do {
                let url = try output.renderedContentURL(for: .quickTimeMovie)
                print("➜ own video goes to \(url.lastPathComponent)")
                try await LiveVideo.develop(video, Recipe(balance: .none, style: .none), to: url)
                answer = "written"
            } catch { answer = "\(error)" }
        } else {
            let live = try #require(PHLivePhotoEditingContext(livePhotoEditingInput: input))
            let count = Mutex(0)
            live.frameProcessor = { frame, _ in count.withLock { $0 += 1 }; return frame.image }
            if way == "silent" { live.audioVolume = 0 }
            if way == "half volume" { live.audioVolume = 0.5 }
            answer = await withCheckedContinuation { continuation in
                let once = Once(continuation)
                live.saveLivePhoto(to: output, options: nil) { ok, error in once.resume("\(ok) \(String(describing: error))") }
                Task { try? await Task.sleep(for: .seconds(25)); once.resume("STOOD STILL") }
            }
            answer += " \(count.withLock { $0 }) frames"
        }
        print("➜ \(way): \(answer) in \(ContinuousClock.now - start)")
        let folder = output.renderedContentURL.deletingLastPathComponent()
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? [] {
            print("➜ \(way): file .\(file.pathExtension) \((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)")
        }
        if answer.contains("STOOD") { return }
        nonisolated(unsafe) let ready = output
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: asset).contentEditingOutput = ready }
            let after = try #require(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject)
            print("➜ \(way): live \(after.mediaSubtypes.contains(.photoLive)), \(PHAssetResource.assetResources(for: after).map(\.type.rawValue))")
        } catch { print("➜ \(way): not changed, \(error)") }
    }

    private func LateDeveloper_kind(_ file: URL) async -> String { await LateDeveloper.kind(ofVideo: file) }

    private func add(_ kind: Kind) async throws -> (String, URL) {
        let name = UUID().uuidString, video = try await make(kind, name)
        let image = try #require(draw(kind.still.0, kind.still.1, 0))
        let photo = URL.temporaryDirectory.appending(path: name + ".heic")
        let destination = try #require(CGImageDestinationCreateWithURL(photo as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [
            kCGImagePropertyMakerAppleDictionary: ["17": name], kCGImagePropertyOrientation: [1, 6, 3, 8][kind.turn],
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        nonisolated(unsafe) var id: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: photo, options: nil)
            request.addResource(with: .pairedVideo, fileURL: video, options: nil)
            id = request.placeholderForCreatedAsset?.localIdentifier
        }
        return (try #require(id), photo)
    }

    private func draw(_ width: Int, _ height: Int, _ number: Int) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for column in 0..<24 {
            for row in 0..<18 {
                context.setFillColor(red: Double(column) / 24, green: Double(row) / 18, blue: Double((column * 7 + row * 5 + number) % 11) / 11, alpha: 1)
                context.fill(CGRect(x: column * width / 24, y: row * height / 18, width: width / 24 + 1, height: height / 18 + 1))
            }
        }
        return context.makeImage()
    }

    private func make(_ kind: Kind, _ name: String) async throws -> URL {
        let file = URL.temporaryDirectory.appending(path: name + ".mov")
        let writer = try AVAssetWriter(outputURL: file, fileType: .mov)
        let note = AVMutableMetadataItem()
        note.identifier = .quickTimeMetadataContentIdentifier
        note.dataType = kCMMetadataBaseDataType_UTF8 as String
        note.value = name as NSString
        writer.metadata = [note]
        let (width, height) = kind.video
        var settings: [String: Any] = [
            AVVideoCodecKey: kind.hevc ? AVVideoCodecType.hevc : .h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ]
        if kind.hdr {
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
            settings[AVVideoCompressionPropertiesKey] = [AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel as String]
        }
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let size = CGSize(width: width, height: height), turn = CGAffineTransform(rotationAngle: .pi / 2 * Double(kind.turn))
        let box = CGRect(origin: .zero, size: size).applying(turn)
        video.transform = turn.concatenating(CGAffineTransform(translationX: -box.minX, y: -box.minY))
        let pixels = kind.hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: pixels, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(video)
        // Written as ordinary video, and renamed below.
        var extra: [(AVAssetWriterInput, AVAssetWriterInputPixelBufferAdaptor)] = []
        for _ in 0..<kind.aux {
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: 320, AVVideoHeightKey: 240,
            ])
            input.transform = video.transform
            input.marksOutputTrackAsEnabled = false
            extra.append((input, AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320,
                kCVPixelBufferHeightKey as String: 240,
            ])))
            writer.add(input)
        }
        let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: kind.lpcm ? [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ] : [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1])
        if kind.sound > 0 { writer.add(sound) }
        let still = try metadata("mdta/com.apple.quicktime.still-image-time", kCMMetadataBaseDataType_SInt8 as String)
        let each = try metadata("mdta/com.apple.quicktime.live-photo-info", kCMMetadataBaseDataType_RawData as String)
        writer.add(still)
        if kind.notes { writer.add(each) }
        let mark = AVAssetWriterInputMetadataAdaptor(assetWriterInput: still)
        let marks = kind.notes ? AVAssetWriterInputMetadataAdaptor(assetWriterInput: each) : nil
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        mark.append(group("mdta/com.apple.quicktime.still-image-time", kCMMetadataBaseDataType_SInt8 as String, 0 as NSNumber, kind.seconds / 2))
        still.markAsFinished()
        if kind.sound > 0 {
            let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44_100, channels: 1, interleaved: true))
            let count = Int(44_100 * kind.sound), length = count * 2
            var block: CMBlockBuffer?, samples: CMSampleBuffer?
            CMBlockBufferCreateWithMemoryBlock(
                allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil, customBlockSource: nil,
                offsetToData: 0, dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
            CMBlockBufferFillDataBytes(with: 0x11, blockBuffer: block!, offsetIntoDestination: 0, dataLength: length)
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: nil, dataBuffer: block!, formatDescription: format.formatDescription, sampleCount: count,
                presentationTimeStamp: .zero, packetDescriptions: nil, sampleBufferOut: &samples)
            while !sound.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            sound.append(samples!)
            sound.markAsFinished()
        }
        let drawing = CIContext()
        for number in 0..<Int(kind.seconds * 30) {
            let time = Double(number) / 30 + kind.start
            var tries = 0
            while !video.isReadyForMoreMediaData, writer.status == .writing, tries < 2_000 { try await Task.sleep(for: .milliseconds(5)); tries += 1 }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try #require(frames.pixelBufferPool), &buffer)
            drawing.render(CIImage(cgImage: try #require(draw(width, height, number))), to: try #require(buffer))
            #expect(frames.append(buffer!, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600)))
            for (input, adaptor) in extra {
                var tries = 0
                while !input.isReadyForMoreMediaData, writer.status == .writing, tries < 2_000 { try await Task.sleep(for: .milliseconds(5)); tries += 1 }
                var small: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &small)
                drawing.render(CIImage(cgImage: try #require(draw(320, 240, number))), to: try #require(small))
                #expect(adaptor.append(small!, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600)))
            }
            if let marks, time < kind.notesUntil, each.isReadyForMoreMediaData {
                marks.append(group("mdta/com.apple.quicktime.live-photo-info", kCMMetadataBaseDataType_RawData as String, Data(repeating: 3, count: 96) as NSData, time))
            }
        }
        video.markAsFinished()
        for (input, _) in extra { input.markAsFinished() }
        if kind.notes { each.markAsFinished() }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? PhotoLibraryError.notSaved }
        if kind.aux > 0 {
            var data = try Data(contentsOf: file), from = data.startIndex, number = 0
            while let found = data.range(of: Data("mhlrvide".utf8), in: from..<data.endIndex) {
                if number > 0 { data.replaceSubrange(found, with: Data("mhlrauxv".utf8)) }
                number += 1
                from = found.upperBound
            }
            try data.write(to: file)
        }
        print("➜ made \(await LateDeveloper_kind(file))")
        return file
    }

    private func metadata(_ name: String, _ type: String) throws -> AVAssetWriterInput {
        var format: CMFormatDescription?
        CMMetadataFormatDescriptionCreateWithMetadataSpecifications(allocator: nil, metadataType: kCMMetadataFormatType_Boxed, metadataSpecifications: [[
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier: name, kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType: type,
        ] as [CFString: Any]] as CFArray, formatDescriptionOut: &format)
        return AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: try #require(format))
    }

    private func group(_ name: String, _ type: String, _ value: any NSCopying & NSObjectProtocol, _ seconds: Double) -> AVTimedMetadataGroup {
        let item = AVMutableMetadataItem()
        item.identifier = AVMetadataIdentifier(name)
        item.dataType = type
        item.value = value
        return AVTimedMetadataGroup(items: [item], timeRange: CMTimeRange(
            start: CMTime(seconds: seconds, preferredTimescale: 600), duration: CMTime(value: 1, timescale: 600)))
    }
}
