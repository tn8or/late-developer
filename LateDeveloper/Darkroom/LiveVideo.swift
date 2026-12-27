import AVFoundation
import Rules
import Synchronization

/// Develops the short video of a Live Photo with the same recipe as the photo. The sound follows along untouched,
/// and so do the marks that tie the video to its photo. If the photo is now another moment of the video, that moment is marked.
enum LiveVideo {
    private static let stillTime = "mdta/com.apple.quicktime.still-image-time"

    static func develop(_ original: URL, _ recipe: Recipe, to copy: URL) async throws {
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
        for type in [AVMediaType.audio, .metadata] {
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
        // Each is used by one task only, and the writer may be asked from anywhere how it is doing.
        nonisolated(unsafe) let target = writer, inputs = untouched
        let progress = Progress()
        async let others: Void = withTaskGroup { group in
            for number in inputs.indices {
                group.addTask { await feed(inputs[number].input, of: target, progress, next: inputs[number].next) }
            }
        }
        await feed(framesIn, of: writer, progress) {
            guard let sample = frames.copyNextSampleBuffer() else { return nil }
            guard let frame = sample.imageBuffer, let pool = buffers.pixelBufferPool else { return true }   // a mark without a picture
            var result: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &result)
            guard let result else { return false }
            draw(Renderer(Picture(frame, quarterTurns: turns), recipe), into: result)
            return buffers.append(result, withPresentationTime: sample.presentationTimeStamp)
        }
        await others

        if reader.status == .completed, writer.status == .writing, !Task.isCancelled { await writer.finishWriting() }
        guard writer.status == .completed else {
            let error = writer.error ?? reader.error ?? PhotoLibraryError.notSaved
            reader.cancelReading()
            writer.cancelWriting()
            throw error
        }
    }

    /// Hands over one piece at a time, as fast as they can be written, until `next` has no more or fails.
    /// It asks now and then instead of waiting to be told, since a writer that has failed tells nobody.
    /// If nothing has moved for a minute it gives up, so one video can't stop the darkroom.
    private static func feed(_ input: AVAssetWriterInput, of writer: AVAssetWriter, _ progress: Progress, next: () -> Bool?) async {
        while writer.status == .writing, !Task.isCancelled {
            if !input.isReadyForMoreMediaData {
                if progress.hasStopped { return writer.cancelWriting() }
                try? await Task.sleep(for: .milliseconds(5))
            } else if next() != true {
                break
            } else {
                progress.moved()
            }
        }
        if writer.status == .writing { input.markAsFinished() }
    }

    /// When any of the tracks last got further. One may well wait long for another.
    private final class Progress: Sendable {
        private let last = Mutex(SuspendingClock.now)
        var hasStopped: Bool { last.withLock { SuspendingClock.now - $0 > .seconds(60) } }
        func moved() { last.withLock { $0 = .now } }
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
