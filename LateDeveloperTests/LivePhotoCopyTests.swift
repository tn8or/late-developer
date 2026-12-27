import AVFoundation
import Foundation
import ImageIO
import Photos
import Rules
import Testing
import UniformTypeIdentifiers
@testable import LateDeveloper

extension ApplePhotosTests {
    @Test func aLivePhotoStaysOneAndCanBeBroughtBack() async throws {
        let (id, photo, video) = try await addLivePhoto()
        try await ApplePhotos().save(try developed(), nextTo: id, recipe: upperPart, mayDownload: false)

        let copy = try #require(newest(besides: id))
        #expect(copy.mediaSubtypes.contains(.photoLive))
        #expect(copy.pixelWidth == 480 && copy.pixelHeight == 480)
        #expect(try await part(.photo, of: copy) == Data(contentsOf: photo))
        #expect(try await part(.pairedVideo, of: copy) == Data(contentsOf: video))
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        try await part(.fullSizePairedVideo, of: copy).write(to: file)
        let moving = AVURLAsset(url: file)
        #expect(try await moving.loadTracks(withMediaType: .video).first?.load(.naturalSize) == CGSize(width: 240, height: 240))
        #expect(try await moving.loadTracks(withMediaType: .audio).count == 1)
        #expect(await livePhoto(copy) != nil, "Photos can play it")

        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: copy).revertAssetContentToOriginal() }
        let reverted = try #require(PHAsset.fetchAssets(withLocalIdentifiers: [copy.localIdentifier], options: nil).firstObject)
        #expect(reverted.mediaSubtypes.contains(.photoLive) && reverted.pixelHeight == 640, "with what was cropped away")

        let original = try #require(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject)
        #expect(original.mediaSubtypes.contains(.photoLive) && original.pixelHeight == 640, "the original is as it was")
    }

    /// Photos keeps the video when the user turns Live off, so the copy does too.
    @Test func aLivePhotoThatIsTurnedOffStaysAStillAndKeepsItsVideo() async throws {
        let (id, _, video) = try await addLivePhoto(isOff: true)
        try await ApplePhotos().save(try developed(), nextTo: id, recipe: upperPart, mayDownload: false)
        let copy = try #require(newest(besides: id))
        #expect(!copy.mediaSubtypes.contains(.photoLive))
        #expect(copy.pixelHeight == 480)
        #expect(try await part(.pairedVideo, of: copy) == Data(contentsOf: video))
    }

    private var upperPart: Recipe { Recipe(balance: .none, style: .none, crop: Crop(x: 0, y: 0, width: 1, height: 0.75, angle: 0)) }

    /// The still of the last Live Photo that was added, developed the way the app does it.
    private func developed() throws -> Data {
        let original = try Data(contentsOf: Self.still)
        return try Renderer(Picture(file: original), upperPart).picture().file(detailsFrom: original, recipe: upperPart, quality: 0.9)
    }

    private static let still = URL.temporaryDirectory.appending(path: "live-still.heic")

    private func addLivePhoto(isOff: Bool = false) async throws -> (id: String, photo: URL, video: URL) {
        let identifier = UUID().uuidString, video = try await makeLiveVideo(identifier: identifier)
        let picture = Picture(width: 480, height: 640, rgba: (0..<480 * 640).flatMap { [UInt8($0 / 480 * 200 / 640), 90, 120, 255] })
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try picture.image(), [kCGImagePropertyMakerAppleDictionary: ["17": identifier]] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        let photo = Self.still
        try (data as Data).write(to: photo)

        nonisolated(unsafe) var created: String?
        nonisolated(unsafe) var problem: (any Error)?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: photo, options: nil)
            request.addResource(with: .pairedVideo, fileURL: video, options: nil)
            guard let placeholder = request.placeholderForCreatedAsset else { return }
            created = placeholder.localIdentifier
            guard isOff else { return }
            let output = PHContentEditingOutput(placeholderForCreatedAsset: placeholder)
            output.adjustmentData = PHAdjustmentData(formatIdentifier: "test", formatVersion: "1", data: Data("off".utf8))
            do {
                try FileManager.default.copyItem(at: photo, to: output.renderedContentURL(for: .heic))
                request.contentEditingOutput = output
            } catch { problem = error }
        }
        if let problem { throw problem }
        return (try #require(created), photo, video)
    }

    private func newest(besides id: String) -> PHAsset? {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "modificationDate", ascending: false)]
        let photos = PHAsset.fetchAssets(with: .image, options: options)
        return photos.objects(at: IndexSet(integersIn: 0..<photos.count)).first { $0.localIdentifier != id }
    }

    private func part(_ type: PHAssetResourceType, of asset: PHAsset) async throws -> Data {
        let resource = try #require(PHAssetResource.assetResources(for: asset).first { $0.type == type })
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: file, options: nil)
        return try Data(contentsOf: file)
    }

    private func livePhoto(_ asset: PHAsset) async -> PHLivePhoto? {
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .highQualityFormat
        return await withCheckedContinuation { done in
            PHImageManager.default().requestLivePhoto(for: asset, targetSize: PHImageManagerMaximumSize, contentMode: .default, options: options) { photo, _ in
                done.resume(returning: photo)
            }
        }
    }
}
