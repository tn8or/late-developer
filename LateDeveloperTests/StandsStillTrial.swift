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
        var aux = 0, lpcm = false, notesUntil = 100.0, channels = 1, rate = 44_100.0, soundFrom = 0.0, auxSize = (320, 240), moreNotes = 0, volume: Float = 1
        var auxOn = false, auxUntil = 100.0, from = 0.0, until = 0.0
    }

    static func crop(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ angle: Double = 0) -> Recipe {
        Recipe(balance: .none, style: .none, crop: Crop(x: x, y: y, width: w, height: h, angle: angle))
    }

    @Test(.disabled()) func all() async throws {
        let whole = Recipe(balance: .none, style: .none)
        var moment = Self.crop(0, 0, 1, 0.75); moment.moment = 1.2
        let (v, t) = ((640, 480), 1.8)
        let kinds: [Kind] = [
            Kind(name: "stereo", video: v, seconds: t, sound: t, lpcm: true, channels: 2),
            Kind(name: "48 kHz", video: v, seconds: t, sound: t, lpcm: true, rate: 48_000),
            Kind(name: "four channels", video: v, seconds: t, sound: t, lpcm: true, channels: 4),
            Kind(name: "four channels 48", video: v, seconds: t, sound: t, lpcm: true, channels: 4, rate: 48_000),
            Kind(name: "four channels aux", video: v, seconds: t, sound: t, notes: true, aux: 4, lpcm: true, notesUntil: 0.6, channels: 4, rate: 48_000),
            Kind(name: "sound starts late", video: v, seconds: t, sound: t, lpcm: true, soundFrom: 0.3),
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

    /// Straight to Photos, with nothing of the app's own. Several times each, since it may be a race.
    @Test func again() async throws {
        let (v, t) = ((640, 480), 1.8)
        _ = (v, t)
        func aux(_ name: String, _ change: (inout Kind) -> Void) -> Kind {
            var kind = Kind(name: name, video: v, seconds: t, sound: t, aux: 4, lpcm: true)
            change(&kind)
            return kind
        }
        let kinds = [
            aux("off") { _ in },
            aux("on") { $0.auxOn = true },
            aux("on, one") { $0.auxOn = true; $0.aux = 1 },
            aux("on, no sound") { $0.auxOn = true; $0.sound = 0 },
            aux("on, real sizes") { $0.auxOn = true; $0.auxSize = (256, 192); $0.video = (1920, 1440); $0.rate = 48_000 },
            aux("on, notes") { $0.auxOn = true; $0.notes = true; $0.moreNotes = 2 },
            aux("off, a frame short") { $0.auxUntil = 1.74 },
            aux("on, a frame short") { $0.auxOn = true; $0.auxUntil = 1.74 },
            aux("off, starts inside") { $0.from = 0.17; $0.seconds = 2; $0.sound = 2 },
            aux("on, starts inside") { $0.auxOn = true; $0.from = 0.17; $0.seconds = 2; $0.sound = 2 },
            aux("off, ends inside") { $0.until = 1.8; $0.seconds = 2; $0.sound = 2 },
            aux("on, ends inside") { $0.auxOn = true; $0.until = 1.8; $0.seconds = 2; $0.sound = 2 },
            aux("off, clip longer than aux") { $0.until = 1.8; $0.seconds = 2; $0.sound = 2; $0.auxUntil = 1.7 },
            aux("on, clip longer than aux") { $0.auxOn = true; $0.until = 1.8; $0.seconds = 2; $0.sound = 2; $0.auxUntil = 1.7 },
        ]
        for kind in kinds {
            do {
                let (_, _, input) = try await ask(kind)
                let first = try await save(input, kind.volume)
                print("➜ \(kind.name): \(first)")
                guard first.contains("STOOD") else { continue }
                for volume: Float in [0.001, 0.5, 1] { print("➜ \(kind.name), volume \(volume): \(try await save(input, volume))") }
            } catch { print("➜ \(kind.name): \(error)") }
        }
    }

    private func save(_ input: PHContentEditingInput, _ volume: Float) async throws -> String {
        let output = PHContentEditingOutput(contentEditingInput: input), start = ContinuousClock.now
        output.adjustmentData = PHAdjustmentData(formatIdentifier: "trial", formatVersion: "1", data: Data("x".utf8))
        let live = try #require(PHLivePhotoEditingContext(livePhotoEditingInput: input)), count = Mutex(0)
        live.frameProcessor = { frame, _ in count.withLock { $0 += 1 }; return frame.image }
        live.audioVolume = volume
        let answer: String = await withCheckedContinuation { continuation in
            let once = Once(continuation)
            live.saveLivePhoto(to: output, options: nil) { ok, error in once.resume("\(ok) \(String(describing: error))") }
            Task { try? await Task.sleep(for: .seconds(12)); once.resume("STOOD STILL") }
        }
        if answer.contains("STOOD") { live.cancel() }
        return "\(answer), \(count.withLock { $0 }) frames in \(ContinuousClock.now - start)"
    }

    private func ask(_ kind: Kind) async throws -> (String, PHAsset, PHContentEditingInput) {
        let (id, _) = try await add(kind), asset = try #require(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject)
        nonisolated(unsafe) let input: PHContentEditingInput = try await withCheckedThrowingContinuation { done in
            asset.requestContentEditingInput(with: nil) { input, _ in
                guard let input else { return done.resume(throwing: PhotoLibraryError.unreadable) }
                nonisolated(unsafe) let input2 = input
                done.resume(returning: input2)
            }
        }
        return (id, asset, input)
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
                AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: kind.auxSize.0, AVVideoHeightKey: kind.auxSize.1,
            ])
            input.transform = video.transform
            input.marksOutputTrackAsEnabled = kind.auxOn
            extra.append((input, AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: kind.auxSize.0,
                kCVPixelBufferHeightKey as String: kind.auxSize.1,
            ])))
            writer.add(input)
        }
        var heard: [String: Any] = [AVFormatIDKey: kind.lpcm ? kAudioFormatLinearPCM : kAudioFormatMPEG4AAC, AVSampleRateKey: kind.rate, AVNumberOfChannelsKey: kind.channels]
        if kind.lpcm {
            heard.merge([
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
            ]) { $1 }
        }
        let layout = AVAudioChannelLayout(layoutTag: kind.channels == 4 ? kAudioChannelLayoutTag_HOA_ACN_SN3D | 4 : kind.channels == 2 ? kAudioChannelLayoutTag_Stereo : kAudioChannelLayoutTag_Mono)!
        heard[AVChannelLayoutKey] = Data(bytes: layout.layout, count: MemoryLayout<AudioChannelLayout>.size)
        let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: heard)
        if kind.sound > 0 { writer.add(sound) }
        let still = try metadata("mdta/com.apple.quicktime.still-image-time", kCMMetadataBaseDataType_SInt8 as String)
        let each = try metadata("mdta/com.apple.quicktime.live-photo-info", kCMMetadataBaseDataType_RawData as String)
        writer.add(still)
        if kind.notes { writer.add(each) }
        let mark = AVAssetWriterInputMetadataAdaptor(assetWriterInput: still)
        let marks = kind.notes ? AVAssetWriterInputMetadataAdaptor(assetWriterInput: each) : nil
        var more: [(AVAssetWriterInput, AVAssetWriterInputMetadataAdaptor)] = []
        for number in 0..<kind.moreNotes {
            let input = try metadata("mdta/com.apple.quicktime.trial-\(number)", kCMMetadataBaseDataType_RawData as String)
            more.append((input, AVAssetWriterInputMetadataAdaptor(assetWriterInput: input)))
            writer.add(input)
        }
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: CMTime(seconds: kind.from, preferredTimescale: 600))
        mark.append(group("mdta/com.apple.quicktime.still-image-time", kCMMetadataBaseDataType_SInt8 as String, 0 as NSNumber, kind.seconds / 2))
        still.markAsFinished()
        if kind.sound > 0 {
            let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: kind.rate, interleaved: true, channelLayout: layout)
            let count = Int(kind.rate * (kind.sound - kind.soundFrom)), length = count * 2 * kind.channels
            var block: CMBlockBuffer?, samples: CMSampleBuffer?
            CMBlockBufferCreateWithMemoryBlock(
                allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil, customBlockSource: nil,
                offsetToData: 0, dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
            CMBlockBufferFillDataBytes(with: 0x11, blockBuffer: block!, offsetIntoDestination: 0, dataLength: length)
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: nil, dataBuffer: block!, formatDescription: format.formatDescription, sampleCount: count,
                presentationTimeStamp: CMTime(seconds: kind.soundFrom, preferredTimescale: 600), packetDescriptions: nil, sampleBufferOut: &samples)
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
            for (input, adaptor) in extra where time < kind.auxUntil {
                var tries = 0
                while !input.isReadyForMoreMediaData, writer.status == .writing, tries < 2_000 { try await Task.sleep(for: .milliseconds(5)); tries += 1 }
                var small: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &small)
                drawing.render(CIImage(cgImage: try #require(draw(kind.auxSize.0, kind.auxSize.1, number))), to: try #require(small))
                #expect(adaptor.append(small!, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600)))
            }
            for (at, (input, adaptor)) in more.enumerated() where input.isReadyForMoreMediaData {
                adaptor.append(group("mdta/com.apple.quicktime.trial-\(at)", kCMMetadataBaseDataType_RawData as String, Data(repeating: 3, count: 96) as NSData, time))
            }
            if let marks, time < kind.notesUntil, each.isReadyForMoreMediaData {
                marks.append(group("mdta/com.apple.quicktime.live-photo-info", kCMMetadataBaseDataType_RawData as String, Data(repeating: 3, count: 96) as NSData, time))
            }
        }
        video.markAsFinished()
        for (input, _) in extra { input.markAsFinished() }
        for (input, _) in more { input.markAsFinished() }
        if kind.notes { each.markAsFinished() }
        if kind.until > 0 { writer.endSession(atSourceTime: CMTime(seconds: kind.until, preferredTimescale: 600)) }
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
