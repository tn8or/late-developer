import AVFoundation
import CoreImage
import Rules
import Synchronization

/// Develops the short video of a Live Photo with the same recipe as the photo. The sound follows along untouched,
/// and so do the marks that tie the video to its photo. If the photo is now another moment of the video, that moment is marked.
enum LiveVideo {
    private static let stillTime = "mdta/com.apple.quicktime.still-image-time"

    /// Without sound when the user has turned it off in Photos.
    static func develop(_ original: URL, _ recipe: Recipe, to copy: URL, hasSound: Bool = true) async throws {
        let video = AVURLAsset(url: original)
        guard let pictures = try await video.loadTracks(withMediaType: .video).first,
              let format = try await pictures.load(.formatDescriptions).first
        else { throw PhotoLibraryError.unreadable }
        let size = try await pictures.load(.naturalSize), turns = quarterTurns(try await pictures.load(.preferredTransform))
        let bitRate = try await pictures.load(.estimatedDataRate)

        let reader = try AVAssetReader(asset: video), writer = try AVAssetWriter(outputURL: copy, fileType: .mov)
        writer.metadata = try await video.load(.metadata)

        // Pictures
        let frames = AVAssetReaderTrackOutput(track: pictures, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        frames.alwaysCopiesSampleData = false
        reader.add(frames)
        let upright = turns % 2 == 0 ? size : CGSize(width: size.height, height: size.width)
        // Video needs an even number of pixels each way.
        let width = even(upright.width * (recipe.crop?.width ?? 1)), height = even(upright.height * (recipe.crop?.height ?? 1))
        var settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: max(Double(bitRate), 1_000_000)],
        ]
        settings[AVVideoColorPropertiesKey] = colours(of: format)
        let framesIn = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let buffers = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: framesIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(framesIn)

        // Sound, and the mark of when the photo was taken
        var untouched: [(input: AVAssetWriterInput, next: () -> Bool?)] = []
        for type in hasSound ? [AVMediaType.audio, .metadata] : [.metadata] {
            for track in try await video.loadTracks(withMediaType: type) {
                guard let format = try await track.load(.formatDescriptions).first else { continue }
                // The other notes the iPhone makes are about the pictures as they were.
                if type == .metadata, recipe.moment != nil || !marksThePhoto(format) { continue }
                let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
                let input = AVAssetWriterInput(mediaType: type, outputSettings: nil, sourceFormatHint: format)
                guard reader.canAdd(output), writer.canAdd(input) else { throw PhotoLibraryError.notSaved }
                reader.add(output)
                writer.add(input)
                untouched.append((input, { output.copyNextSampleBuffer().map(input.append) }))
            }
        }
        if let moment = recipe.moment {
            let (input, group) = try mark(at: moment)
            guard writer.canAdd(input) else { throw PhotoLibraryError.notSaved }
            let marks = AVAssetWriterInputMetadataAdaptor(assetWriterInput: input)
            writer.add(input)
            var isMarked = false
            untouched.append((input, {
                if isMarked { return nil }
                isMarked = true
                return marks.append(group)
            }))
        }

        guard reader.startReading(), writer.startWriting() else { throw reader.error ?? writer.error ?? PhotoLibraryError.unreadable }
        writer.startSession(atSourceTime: .zero)
        let developed: () -> Bool? = {
            guard let sample = frames.copyNextSampleBuffer() else { return nil }
            guard let frame = sample.imageBuffer, let pool = buffers.pixelBufferPool else { return true }   // a mark without a picture
            var result: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &result)
            guard let result else { return false }
            draw(Renderer(Picture(frame, quarterTurns: turns), recipe), into: result)
            return buffers.append(result, withPresentationTime: sample.presentationTimeStamp)
        }
        guard await transfer([(input: framesIn, next: developed)] + untouched, from: reader, to: writer) else {
            try Task.checkCancellation()
            throw PhotoLibraryError.notSaved
        }
        guard writer.status == .completed else {
            let error = writer.error ?? reader.error ?? PhotoLibraryError.notSaved
            reader.cancelReading()
            writer.cancelWriting()
            throw error
        }
    }

    /// Writes all the tracks and finishes the file. Each track has a thread of its own, since the reader may keep one waiting,
    /// and Swift has few to share. `next` hands over one piece, and returns nil when there are no more, or false if it failed.
    ///
    /// False if the task was cancelled, or nothing has moved for as long as `patience`. Then the reader and the writer must be left alone:
    /// a thread that waits for an answer can't be stopped, so it is left behind, and the last one to come back tidies up.
    static func transfer(
        _ tracks: [(input: AVAssetWriterInput, next: () -> Bool?)], from reader: AVAssetReader, to writer: AVAssetWriter,
        patience: Duration = .seconds(60)
    ) async -> Bool {
        // Each track is used by one thread only, and the writer may be asked from anywhere how it is doing.
        nonisolated(unsafe) let tracks = tracks, reader = reader, writer = writer
        let progress = Progress(), threads = DispatchGroup(), watch = DispatchQueue(label: "dk.latedeveloper.video.watch")
        return await withTaskCancellationHandler {
            await withCheckedContinuation { answer in
                progress.begin(answer)
                for number in tracks.indices {
                    DispatchQueue(label: "dk.latedeveloper.video.\(number)").async(group: threads) {
                        feed(tracks[number].input, of: writer, progress, next: tracks[number].next)
                    }
                }
                threads.notify(queue: watch) {
                    if progress.isOver {
                        reader.cancelReading()
                        writer.cancelWriting()
                    } else if reader.status == .completed, writer.status == .writing {
                        progress.moved()
                        writer.finishWriting { progress.end(true) }
                    } else {
                        progress.end(true)
                    }
                }
                progress.giveUp(after: patience, on: watch)
            }
        } onCancel: {
            progress.end(false)
        }
    }

    /// Hands over one piece at a time, as fast as they can be written, until `next` has no more or fails.
    /// It asks now and then instead of waiting to be told, since a writer that has failed tells nobody.
    private static func feed(_ input: AVAssetWriterInput, of writer: AVAssetWriter, _ progress: Progress, next: () -> Bool?) {
        while writer.status == .writing, !progress.isOver {
            if !input.isReadyForMoreMediaData {
                Thread.sleep(forTimeInterval: 0.005)
            } else if autoreleasepool(invoking: next) != true {
                break
            } else {
                progress.moved()
            }
        }
        if writer.status == .writing, !progress.isOver { input.markAsFinished() }
    }

    /// When any of the tracks last got further, since one may well wait long for another, and who waits for the result.
    private final class Progress: Sendable {
        private struct State {
            var last = SuspendingClock.now
            var isOver = false
            var answer: CheckedContinuation<Bool, Never>?
        }
        private let state = Mutex(State())

        var isOver: Bool { state.withLock { $0.isOver } }
        func moved() { state.withLock { $0.last = .now } }

        func begin(_ answer: CheckedContinuation<Bool, Never>) {
            let isLate = state.withLock { state in
                if !state.isOver { state.answer = answer }
                return state.isOver
            }
            if isLate { answer.resume(returning: false) }   // cancelled before it began
        }

        /// Only the first answer counts.
        func end(_ isDone: Bool) {
            let answer = state.withLock { state in
                defer { state.answer = nil }
                state.isOver = true
                return state.answer
            }
            answer?.resume(returning: isDone)
        }

        func giveUp(after patience: Duration, on queue: DispatchQueue) {
            queue.asyncAfter(deadline: .now() + 1) { [self] in
                if isOver { return }
                if state.withLock({ SuspendingClock.now - $0.last > patience }) { end(false) } else { giveUp(after: patience, on: queue) }
            }
        }
    }

    /// One frame of it, for when Photos writes the video.
    static func developed(_ frame: CIImage, _ recipe: Recipe, _ drawing: CIContext) -> CIImage? {
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        guard let image = drawing.createCGImage(frame, from: frame.extent, format: .RGBA8, colorSpace: space),
              let picture = try? Picture(image) else { return nil }
        let renderer = Renderer(picture, recipe)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(
            nil, even(Double(renderer.width)), even(Double(renderer.height)), kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer
        )
        guard let buffer else { return nil }
        draw(renderer, into: buffer)
        return CIImage(cvPixelBuffer: buffer, options: [.colorSpace: space])
    }

    private static func draw(_ renderer: Renderer, into buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let width = min(CVPixelBufferGetWidth(buffer), renderer.width), height = CVPixelBufferGetHeight(buffer)
        let rowLength = CVPixelBufferGetBytesPerRow(buffer)
        nonisolated(unsafe) let out = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let strip = 64
        DispatchQueue.concurrentPerform(iterations: (height + strip - 1) / strip) { number in
            let rows = number * strip..<min((number + 1) * strip, height, renderer.height)
            if rows.isEmpty { return }
            let pixels = renderer.rows(rows)
            for row in rows {
                for x in 0..<width {
                    let from = ((row - rows.lowerBound) * renderer.width + x) * 4, to = row * rowLength + x * 4
                    out[to] = pixels[from + 2]
                    out[to + 1] = pixels[from + 1]
                    out[to + 2] = pixels[from]
                    out[to + 3] = 255
                }
            }
        }
    }

    /// Rounded down, so the picture always fills it.
    private static func even(_ length: Double) -> Int { max(Int(length + 0.5) / 2 * 2, 2) }

    /// How many quarter turns clockwise bring the stored pictures upright.
    private static func quarterTurns(_ transform: CGAffineTransform) -> Int {
        (Int((atan2(transform.b, transform.a) / (.pi / 2)).rounded()) + 4) % 4
    }

    /// The mark that the camera makes, at another time.
    private static func mark(at seconds: Double) throws -> (AVAssetWriterInput, AVTimedMetadataGroup) {
        let type = kCMMetadataBaseDataType_SInt8 as String
        let item = AVMutableMetadataItem()
        item.identifier = AVMetadataIdentifier(stillTime)
        item.dataType = type
        item.value = 0 as NSNumber
        var format: CMFormatDescription?
        CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: nil, metadataType: kCMMetadataFormatType_Boxed, metadataSpecifications: [[
                kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier: stillTime,
                kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType: type,
            ] as [CFString: Any]] as CFArray, formatDescriptionOut: &format)
        guard let format else { throw PhotoLibraryError.notSaved }
        let start = CMTime(seconds: seconds, preferredTimescale: 600)
        return (
            AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: format),
            AVTimedMetadataGroup(items: [item], timeRange: CMTimeRange(start: start, duration: CMTime(value: 1, timescale: 600)))
        )
    }

    private static func marksThePhoto(_ format: CMFormatDescription) -> Bool {
        (CMMetadataFormatDescriptionGetIdentifiers(format) as? [String])?.contains(stillTime) == true
    }

    private static func colours(of format: CMFormatDescription) -> [String: Any]? {
        guard let primaries = format.extensions[.colorPrimaries]?.propertyListRepresentation,
              let transfer = format.extensions[.transferFunction]?.propertyListRepresentation,
              let matrix = format.extensions[.yCbCrMatrix]?.propertyListRepresentation else { return nil }
        return [AVVideoColorPrimariesKey: primaries, AVVideoTransferFunctionKey: transfer, AVVideoYCbCrMatrixKey: matrix]
    }
}

private extension Picture {
    /// A frame of a video, upright.
    init(_ frame: CVPixelBuffer, quarterTurns turns: Int) {
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let width = CVPixelBufferGetWidth(frame), height = CVPixelBufferGetHeight(frame), rowLength = CVPixelBufferGetBytesPerRow(frame)
        let bytes = CVPixelBufferGetBaseAddress(frame)!.assumingMemoryBound(to: UInt8.self)
        let across = turns % 2 == 0 ? width : height, down = turns % 2 == 0 ? height : width
        let rgba = [UInt8](unsafeUninitializedCapacity: width * height * 4) { out, count in
            var next = 0
            for y in 0..<down {
                for x in 0..<across {
                    let (column, row) = switch turns {
                    case 1: (y, height - 1 - x)
                    case 2: (width - 1 - x, height - 1 - y)
                    case 3: (width - 1 - y, x)
                    default: (x, y)
                    }
                    let from = row * rowLength + column * 4
                    out[next] = bytes[from + 2]
                    out[next + 1] = bytes[from + 1]
                    out[next + 2] = bytes[from]
                    out[next + 3] = 255
                    next += 4
                }
            }
            count = next
        }
        self.init(width: across, height: down, rgba: rgba)
    }
}
