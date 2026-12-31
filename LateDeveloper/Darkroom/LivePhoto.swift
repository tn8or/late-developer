import AVFoundation
import Photos

/// The short video in a Live Photo.
extension ApplePhotos {
    /// Enough to catch a still moment, and few enough to look at one by one.
    private static let framesPerSecond = 12
    /// Further away the phone is often on its way up or down.
    private static let reach = 1.5

    func frames(of id: String, longestSide: Int, mayDownload: Bool) async throws -> [VideoFrame] {
        let file = try await Self.video(of: id, mayDownload: mayDownload)
        defer { try? FileManager.default.removeItem(at: file) }
        return try await videoFrames(in: file, longestSide: longestSide, perSecond: Self.framesPerSecond, reach: Self.reach)
    }

    func frame(of id: String, at seconds: Double, mayDownload: Bool) async throws -> CGImage {
        let file = try await Self.video(of: id, mayDownload: mayDownload)
        defer { try? FileManager.default.removeItem(at: file) }
        return try await videoFrame(in: file, at: seconds)
    }

    /// A copy of the video, which the caller deletes. If the user has edited the photo, it is the edited video, but never the one this app made.
    private static func video(of id: String, mayDownload: Bool) async throws -> URL {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { throw PhotoLibraryError.missing }
        let resources = PHAssetResource.assetResources(for: asset)
        let isEdited = !hasOwnEdit(asset) && resources.contains { $0.type == .adjustmentData }
        guard let video = resources.first(where: { $0.type == (isEdited ? .fullSizePairedVideo : .pairedVideo) })
        else { throw PhotoLibraryError.missing }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = mayDownload
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        let isWritten = await withCheckedContinuation { continuation in
            PHAssetResourceManager.default().writeData(for: video, toFile: file, options: options) { error in
                continuation.resume(returning: error == nil)
            }
        }
        guard isWritten else {
            try? FileManager.default.removeItem(at: file)
            throw PhotoLibraryError.unreadable
        }
        return file
    }
}

func videoFrames(in file: URL, longestSide: Int, perSecond: Int, reach: Double) async throws -> [VideoFrame] {
    let video = AVURLAsset(url: file)
    let length = try await video.load(.duration).seconds
    let photo = await stillTime(in: video) ?? length / 2
    let reader = frameReader(video)
    reader.maximumSize = CGSize(width: longestSide, height: longestSide)
    var frames: [VideoFrame] = []
    for number in 0..<max(0, Int(length * Double(perSecond))) {
        let seconds = Double(number) / Double(perSecond)
        guard abs(seconds - photo) <= reach, let image = try? await reader.image(at: time(seconds)).image else { continue }
        frames.append(VideoFrame(seconds: seconds, fromPhoto: seconds - photo, image: image))
    }
    return frames
}

func videoFrame(in file: URL, at seconds: Double) async throws -> CGImage {
    guard let image = try? await frameReader(AVURLAsset(url: file)).image(at: time(seconds)).image else { throw PhotoLibraryError.unreadable }
    return image
}

private func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }

private func frameReader(_ video: AVURLAsset) -> AVAssetImageGenerator {
    let reader = AVAssetImageGenerator(asset: video)
    reader.appliesPreferredTrackTransform = true
    // Exactly the frame that was judged, not one nearby.
    reader.requestedTimeToleranceBefore = .zero
    reader.requestedTimeToleranceAfter = .zero
    return reader
}

/// When in the video the photo was taken. The camera marks it in a track of its own.
func stillTime(in video: AVURLAsset) async -> Double? {
    for track in (try? await video.loadTracks(withMediaType: .metadata)) ?? [] {
        guard let reader = try? AVAssetReader(asset: video) else { return nil }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        let marks = AVAssetReaderOutputMetadataAdaptor(assetReaderTrackOutput: output)
        guard reader.canAdd(output) else { continue }
        reader.add(output)
        guard reader.startReading() else { continue }
        while let mark = marks.nextTimedMetadataGroup() {
            if mark.items.contains(where: { $0.identifier?.rawValue == "mdta/com.apple.quicktime.still-image-time" }) {
                reader.cancelReading()
                return mark.timeRange.start.seconds
            }
        }
    }
    return nil
}
