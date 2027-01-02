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
    @Test(.disabled()) func again() async throws {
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

    private func list(_ output: PHContentEditingOutput) -> String {
        let folder = output.renderedContentURL.deletingLastPathComponent()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return "[" + files.map { "\($0.lastPathComponent.suffix(14)) \((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1)" }.joined(separator: ", ") + "]"
    }

    private func videos(_ output: PHContentEditingOutput) -> [URL] {
        let folder = output.renderedContentURL.deletingLastPathComponent()
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension.lowercased() == "mov" }
    }

    private func marks(_ photo: URL?, _ video: URL?) async -> String {
        var text = ""
        if let photo, let source = CGImageSourceCreateWithURL(photo as CFURL, nil),
           let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            text += "photo \(all[kCGImagePropertyPixelWidth] ?? 0)x\(all[kCGImagePropertyPixelHeight] ?? 0) turn \(all[kCGImagePropertyOrientation] ?? 0) id \((all[kCGImagePropertyMakerAppleDictionary] as? [String: Any])?["17"] ?? "none")"
        }
        if let video {
            let asset = AVURLAsset(url: video), all = (try? await asset.load(.metadata)) ?? []
            let id = try? await all.first { $0.identifier == .quickTimeMetadataContentIdentifier }?.load(.stringValue)
            text += " video \(await LateDeveloper_kind(video)) id \(id ?? "none") still \(await stillTime(in: asset) ?? -1)"
        }
        return text
    }

    /// What Photos has now.
    private func look(_ id: String) async -> String {
        try? await Task.sleep(for: .seconds(1))
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return "gone" }
        var text = "live \(asset.mediaSubtypes.contains(.photoLive)) edited \(asset.hasAdjustments) \(asset.pixelWidth)x\(asset.pixelHeight) parts \(PHAssetResource.assetResources(for: asset).map(\.type.rawValue))"
        if let video = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .fullSizePairedVideo }) {
            let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
            do {
                try await PHAssetResourceManager.default().writeData(for: video, toFile: file, options: nil)
                text += " \(await marks(nil, file))"
            } catch { text += " video \(error)" }
        }
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .highQualityFormat
        let live: String = await withCheckedContinuation { continuation in
            let once = Once(continuation)
            PHImageManager.default().requestLivePhoto(for: asset, targetSize: CGSize(width: 800, height: 800), contentMode: .aspectFit, options: options) { photo, info in
                once.resume("live photo \(photo.map { "\($0.size)" } ?? "none") \(info?[PHImageErrorKey] ?? "")")
            }
            Task { try? await Task.sleep(for: .seconds(15)); once.resume("live photo never came") }
        }
        return text + " " + live
    }

    private func commit(_ asset: PHAsset, _ output: PHContentEditingOutput) async -> String {
        nonisolated(unsafe) let asset = asset, output = output
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: asset).contentEditingOutput = output }
            return "committed"
        } catch { return "not committed: \(error as NSError) \((error as NSError).userInfo)" }
    }

    private func still(_ original: URL, _ recipe: Recipe, _ output: PHContentEditingOutput, id: String?) throws {
        let data = try Data(contentsOf: original)
        let image = try Renderer(Picture(file: data), recipe).picture().file(detailsFrom: data, recipe: recipe, quality: 0.9)
        let source = try #require(CGImageSourceCreateWithData(image as CFData, nil))
        let destination = try #require(CGImageDestinationCreateWithURL(output.renderedContentURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImageFromSource(destination, source, 0, id.map { [kCGImagePropertyMakerAppleDictionary: ["17": $0]] as CFDictionary })
        #expect(CGImageDestinationFinalize(destination))
    }

    @Test func around() async throws {
        func aux(_ name: String, _ change: (inout Kind) -> Void) -> Kind {
            var kind = Kind(name: name, video: (640, 480), seconds: 1.8, sound: 1.8, aux: 4, lpcm: true)
            change(&kind)
            return kind
        }
        let recipe = Self.crop(0, 0, 1, 0.75)
        func output(_ input: PHContentEditingInput) -> PHContentEditingOutput {
            let output = PHContentEditingOutput(contentEditingInput: input)
            output.adjustmentData = PHAdjustmentData(formatIdentifier: "trial", formatVersion: "1", data: Data("x".utf8))
            return output
        }

        do {   // 1. how it looks when Photos does it itself
            let (id, asset, input) = try await ask(aux("off") { _ in }), out = output(input)
            print("➜ 1 before \(list(out))")
            print("➜ 1 \(try await save(input, 1, out)) \(list(out))")
            print("➜ 1 wrote \(await marks(out.renderedContentURL, videos(out).first))")
            print("➜ 1 \(await commit(asset, out)) \(await look(id))")
        } catch { print("➜ 1 \(error)") }

        do {   // 2. with nothing to do for each frame, and after showing it first
            let (_, _, input) = try await ask(aux("on") { $0.auxOn = true })
            for way in ["no processor", "prepared first"] {
                let out = output(input), live = try #require(PHLivePhotoEditingContext(livePhotoEditingInput: input))
                if way == "prepared first" {
                    live.frameProcessor = { frame, _ in frame.image }
                    let shown: String = await withCheckedContinuation { continuation in
                        let once = Once(continuation)
                        live.prepareLivePhotoForPlayback(withTargetSize: CGSize(width: 400, height: 400), options: nil) { photo, error in once.resume("\(photo != nil) \(String(describing: error))") }
                        Task { try? await Task.sleep(for: .seconds(12)); once.resume("never") }
                    }
                    print("➜ 2 shown \(shown)")
                }
                let answer: String = await withCheckedContinuation { continuation in
                    let once = Once(continuation)
                    live.saveLivePhoto(to: out, options: nil) { ok, error in once.resume("\(ok) \(String(describing: error))") }
                    Task { try? await Task.sleep(for: .seconds(12)); once.resume("STOOD STILL") }
                }
                print("➜ 2 \(way): \(answer) \(list(out))")
                live.cancel()
            }
        } catch { print("➜ 2 \(error)") }

        do {   // 3. only the photo
            let (id, asset, input) = try await ask(aux("on") { $0.auxOn = true }), out = output(input)
            try still(try #require(input.fullSizeImageURL), recipe, out, id: nil)
            print("➜ 3 only the photo: \(await commit(asset, out)) \(await look(id))")
        } catch { print("➜ 3 \(error)") }

        for (way, wait) in [("after the stall", 8.0), ("cancelled at once", 0.0), ("cancelled soon", 0.5)] {   // 4. the app's own video where Photos began its own
            do {
                let (id, asset, input) = try await ask(aux("on") { $0.auxOn = true }), out = output(input)
                let live = try #require(PHLivePhotoEditingContext(livePhotoEditingInput: input))
                live.frameProcessor = { frame, _ in frame.image }
                let answer = Mutex("nothing")
                live.saveLivePhoto(to: out, options: nil) { ok, error in answer.withLock { $0 = "\(ok) \((error as NSError?)?.code ?? 0)" } }
                try await Task.sleep(for: .seconds(wait))
                let before = list(out), seen = videos(out)
                live.cancel()
                try await Task.sleep(for: .seconds(3))
                print("➜ 4 \(way): \(before), after \(list(out)), answer \(answer.withLock { $0 })")
                guard let place = seen.first ?? videos(out).first else { continue }
                let original = try await ApplePhotos.video(of: id, mayDownload: false)
                try? FileManager.default.removeItem(at: place)
                try await LiveVideo.develop(original, recipe, to: place)
                let mark = try await AVURLAsset(url: original).load(.metadata).first { $0.identifier == .quickTimeMetadataContentIdentifier }?.load(.stringValue)
                try still(try #require(input.fullSizeImageURL), recipe, out, id: mark)
                print("➜ 4 \(way): \(list(out)) \(await marks(out.renderedContentURL, place))")
                print("➜ 4 \(way): \(await commit(asset, out)) \(await look(id))")
            } catch { print("➜ 4 \(way): \(error)") }
        }
    }

    private func save(_ input: PHContentEditingInput, _ volume: Float, _ given: PHContentEditingOutput? = nil) async throws -> String {
        let output = given ?? PHContentEditingOutput(contentEditingInput: input), start = ContinuousClock.now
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
