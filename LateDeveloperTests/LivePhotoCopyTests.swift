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
        _ = try await ApplePhotos().save(try developed(photo), nextTo: id, recipe: upperPart, mayDownload: false)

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

    /// "Hold the camera still" may use a frame of the video instead of the photo.
    @Test func aLivePhotoFromAnotherMomentOfItsVideoStaysOne() async throws {
        let (id, photo, video) = try await addLivePhoto()
        var recipe = upperPart
        recipe.moment = 0.25
        let frame = try Picture(await videoFrame(in: video, at: 0.25))
        let still = try Renderer(frame, recipe).picture().file(detailsFrom: Data(contentsOf: photo), quality: 0.9)
        _ = try await ApplePhotos().save(still, nextTo: id, recipe: recipe, mayDownload: false)

        let copy = try #require(newest(besides: id))
        #expect(copy.mediaSubtypes.contains(.photoLive), "Photos turned the pair down, and the copy became an ordinary photo")
        #expect(copy.pixelWidth == 240 && copy.pixelHeight == 240)
        #expect(await livePhoto(copy) != nil, "Photos can play it")
        #expect(try await part(.photo, of: copy) == Data(contentsOf: photo))
        #expect(try await part(.pairedVideo, of: copy) == Data(contentsOf: video))
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        try await part(.fullSizePairedVideo, of: copy).write(to: file)
        #expect(await stillTime(in: AVURLAsset(url: file)) == 0.25)
    }

    /// Photos keeps the video when the user turns Live off, so the copy does too.
    @Test func aLivePhotoThatIsTurnedOffStaysAStillAndKeepsItsVideo() async throws {
        let (id, photo, video) = try await addLivePhoto(isOff: true)
        _ = try await ApplePhotos().save(try developed(photo), nextTo: id, recipe: upperPart, mayDownload: false)
        let copy = try #require(newest(besides: id))
        #expect(!copy.mediaSubtypes.contains(.photoLive))
        #expect(copy.pixelHeight == 480)
        #expect(try await part(.pairedVideo, of: copy) == Data(contentsOf: video))
    }

    /// With a real pair from a camera: TEST_RUNNER_LIVE_PHOTO is the path of the photo, and the video beside it has the same name.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_PHOTO"] != nil))
    func aRealLivePhotoStaysOneWithItsHDR() async throws {
        let photo = URL(filePath: try #require(ProcessInfo.processInfo.environment["LIVE_PHOTO"])), name = photo.deletingPathExtension()
        let video = try #require(["MOV", "mov"].map { name.appendingPathExtension($0) }.first { FileManager.default.fileExists(atPath: $0.path) })
        let id = try await add(photo, video)
        let clock = ContinuousClock(), start = clock.now
        let still = try developed(photo), between = clock.now
        _ = try await ApplePhotos().save(still, nextTo: id, recipe: upperPart, mayDownload: false)
        print("➜ photo \(between - start), video and saving \(clock.now - between)")

        let copy = try #require(newest(besides: id))
        #expect(copy.mediaSubtypes.contains(.photoLive))
        #expect(await livePhoto(copy) != nil, "Photos can play it")
        #expect(try await part(.photo, of: copy) == Data(contentsOf: photo))
        #expect(try await part(.pairedVideo, of: copy) == Data(contentsOf: video))
        let before = try #require(CGImageSourceCreateWithURL(photo as CFURL, nil))
        let after = try #require(CGImageSourceCreateWithData(try await part(.fullSizePhoto, of: copy) as CFData, nil))
        print("➜ HDR layers before \(HDRLayer.layers(of: before).count), after \(HDRLayer.layers(of: after).count)")
        #expect(HDRLayer.layers(of: before).isEmpty == HDRLayer.layers(of: after).isEmpty)
    }

    var upperPart: Recipe { Recipe(balance: .none, style: .none, crop: Crop(x: 0, y: 0, width: 1, height: 0.75, angle: 0)) }

    /// The way the app does it.
    func developed(_ photo: URL) throws -> Data {
        let original = try Data(contentsOf: photo)
        return try Renderer(Picture(file: original), upperPart).picture().file(detailsFrom: original, recipe: upperPart, quality: 0.9)
    }

    func addLivePhoto(
        isOff: Bool = false, isOnItsSide: Bool = false, hasHDR: Bool = false, extraTracks: Int = 0, areOn: Bool = false
    ) async throws -> (id: String, photo: URL, video: URL) {
        let identifier = UUID().uuidString, video = try await makeLiveVideo(identifier: identifier, extraTracks: extraTracks, areOn: areOn)
        var pixels: [UInt8] = []
        // The left of a picture that is stored on its side is the top of the upright one.
        let width = isOnItsSide ? 640 : 480, height = isOnItsSide ? 480 : 640
        for y in 0..<height { for x in 0..<width { pixels += [UInt8((isOnItsSide ? x : y) * 200 / 640), 90, 120, 255] } }
        let picture = Picture(width: width, height: height, rgba: pixels)
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try picture.image(), [
            kCGImagePropertyMakerAppleDictionary: ["17": identifier], kCGImagePropertyOrientation: isOnItsSide ? 6 : 1,
        ] as CFDictionary)
        if hasHDR {
            let reading = CGImageMetadataCreateMutable()
            CGImageMetadataRegisterNamespaceForPrefix(reading, "http://ns.apple.com/HDRGainMap/1.0/" as CFString, "HDRGainMap" as CFString, nil)
            CGImageMetadataSetValueWithPath(reading, nil, "HDRGainMap:HDRGainMapVersion" as CFString, 65_536 as CFNumber)
            CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeHDRGainMap, [
                kCGImageAuxiliaryDataInfoData: Data(repeating: 200, count: width * height / 4), kCGImageAuxiliaryDataInfoMetadata: reading,
                kCGImageAuxiliaryDataInfoDataDescription: [
                    kCGImagePropertyWidth: width / 2, kCGImagePropertyHeight: height / 2, kCGImagePropertyBytesPerRow: width / 2,
                    kCGImagePropertyPixelFormat: Int(kCVPixelFormatType_OneComponent8),
                ],
            ] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
        let photo = URL.temporaryDirectory.appending(path: UUID().uuidString + ".heic")
        try (data as Data).write(to: photo)
        return (try await add(photo, video, isOff: isOff), photo, video)
    }

    func add(_ photo: URL, _ video: URL? = nil, isOff: Bool = false) async throws -> String {
        nonisolated(unsafe) var created: String?
        nonisolated(unsafe) var problem: (any Error)?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: photo, options: nil)
            if let video { request.addResource(with: .pairedVideo, fileURL: video, options: nil) }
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
        return try #require(created)
    }

    private func newest(besides id: String) -> PHAsset? {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "modificationDate", ascending: false)]
        let photos = PHAsset.fetchAssets(with: .image, options: options)
        return photos.objects(at: IndexSet(integersIn: 0..<photos.count)).first { $0.localIdentifier != id }
    }

    func part(_ type: PHAssetResourceType, of asset: PHAsset) async throws -> Data {
        let resource = try #require(PHAssetResource.assetResources(for: asset).first { $0.type == type })
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: file, options: nil)
        return try Data(contentsOf: file)
    }

    func livePhoto(_ asset: PHAsset) async -> PHLivePhoto? {
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .highQualityFormat
        return await withCheckedContinuation { done in
            PHImageManager.default().requestLivePhoto(for: asset, targetSize: PHImageManagerMaximumSize, contentMode: .default, options: options) { photo, _ in
                done.resume(returning: photo)
            }
        }
    }
}
