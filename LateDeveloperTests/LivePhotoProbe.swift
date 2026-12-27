import CoreImage
import Foundation
import ImageIO
import Photos
import Rules
import Testing
import UniformTypeIdentifiers
@testable import LateDeveloper

/// Temporary, for LATE-97: tries the ways a Live Photo might be saved, and prints what Photos says to each.
/// It never fails, and it only adds photos to the simulator's own library.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PHOTOS_ALLOWED"] == "1"), .timeLimit(.minutes(3)))
struct LivePhotoProbe {
    private typealias Part = (type: PHAssetResourceType, url: URL)

    @Test func a_whichKindsGoTogether() {
        for types in [[1, 9], [1, 5, 7], [1, 9, 5, 7], [1, 9, 5, 10, 7], [1, 9, 5, 10], [1, 9, 10, 7], [1, 4, 5, 7], [1, 4, 9, 5, 10, 7]] {
            say("supports \(types)", PHAssetCreationRequest.supportsAssetResourceTypes(types.map { NSNumber(value: $0) }))
        }
    }

    @Test func b_howTheUntouchedPhotoIsTaken() async throws {
        for hasEnding in [true, false] {
            for moves in [true, false] {
                for isEdited in [true, false] {
                    let photo = try still(width: 480, height: 640, identifier: nil, ending: hasEnding ? ".heic" : "")
                    let edit = try still(width: 480, height: 480, identifier: nil)
                    _ = await add("photo, ending \(hasEnding), moved \(moves), edited \(isEdited)", [(.photo, photo)], moves: moves, edit: isEdited ? edit : nil)
                }
            }
        }
    }

    @Test func c_aLivePhotoInParts() async throws {
        let (photo, video, newPhoto, newVideo) = try await pairs()
        _ = await add("live, original only", [(.photo, photo), (.pairedVideo, video)])
        _ = await add("live, developed only", [(.photo, newPhoto), (.pairedVideo, newVideo)])
        _ = await add("live, original with an edited still", [(.photo, photo), (.pairedVideo, video)], edit: newPhoto)

        // Borrows the note that Photos itself writes for an edited photo.
        guard let edited = await add("photo for its note", [(.photo, photo)], edit: newPhoto),
              let resource = PHAssetResource.assetResources(for: edited).first(where: { $0.type == .adjustmentData }) else { return }
        let note = file(".plist")
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: note, options: nil)
        let plist = try? PropertyListSerialization.propertyList(from: Data(contentsOf: note), format: nil)
        say("note \(resource.originalFilename) \(resource.uniformTypeIdentifier)", plist ?? "no plist")
        _ = await add("photo in parts", [(.photo, photo), (.fullSizePhoto, newPhoto), (.adjustmentData, note)])
        _ = await add("live in parts", [
            (.photo, photo), (.pairedVideo, video), (.fullSizePhoto, newPhoto), (.fullSizePairedVideo, newVideo), (.adjustmentData, note),
        ])
        _ = await add("live in parts without a note", [
            (.photo, photo), (.pairedVideo, video), (.fullSizePhoto, newPhoto), (.fullSizePairedVideo, newVideo),
        ])
    }

    /// First the untouched pair as a new photo, then Photos' own way to edit a Live Photo, on that new photo.
    @Test func d_aLivePhotoInTwoSteps() async throws {
        let (photo, video, _, _) = try await pairs()
        guard let asset = await add("two steps, first", [(.photo, photo), (.pairedVideo, video)]) else { return }
        let input: PHContentEditingInput? = await withCheckedContinuation { done in
            asset.requestContentEditingInput(with: nil) { input, _ in done.resume(returning: input) }
        }
        guard let input else { return say("two steps", "no input") }
        guard let context = PHLivePhotoEditingContext(livePhotoEditingInput: input) else { return say("two steps", "no context") }
        say("two steps, still at", context.photoTime.seconds)
        context.frameProcessor = { frame, _ in
            let all = frame.image.extent
            return frame.image.cropped(to: CGRect(x: all.minX, y: all.minY + all.height / 4, width: all.width, height: all.height * 3 / 4))
        }
        let output = PHContentEditingOutput(contentEditingInput: input)
        output.adjustmentData = PHAdjustmentData(formatIdentifier: "dk.latedeveloper.app", formatVersion: "1", data: Data("developed".utf8))
        let clock = ContinuousClock(), start = clock.now
        let problem: (any Error)? = await withCheckedContinuation { done in
            context.saveLivePhoto(to: output, options: nil) { _, error in done.resume(returning: error) }
        }
        say("two steps, rendered in \(clock.now - start)", problem.map { "\($0 as NSError)" } ?? "ok")
        if problem != nil { return }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: asset).contentEditingOutput = output }
            describe("two steps, second", asset.localIdentifier)
        } catch {
            say("two steps, second", error as NSError)
        }
    }

    // MARK: Helpers

    /// An original pair and a developed one. The developed pair has lost its lowest quarter.
    private func pairs() async throws -> (URL, URL, URL, URL) {
        let identifier = UUID().uuidString
        let video = try await makeLiveVideo(identifier: identifier), newVideo = file(".mov")
        let recipe = Recipe(balance: .none, style: .none, crop: Crop(x: 0, y: 0, width: 1, height: 0.75, angle: 0))
        try await LiveVideo.develop(video, recipe, to: newVideo)
        return (try still(width: 480, height: 640, identifier: identifier), video, try still(width: 480, height: 480, identifier: identifier), newVideo)
    }

    private func still(width: Int, height: Int, identifier: String?, ending: String = ".heic") throws -> URL {
        let url = file(ending), data = NSMutableData()
        let picture = Picture(width: width, height: height, rgba: (0..<width * height).flatMap { [UInt8($0 / width * 200 / height), 90, 120, 255] })
        let details = identifier.map { [kCGImagePropertyMakerAppleDictionary: ["17": $0]] as CFDictionary }
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try picture.image(), details)
        #expect(CGImageDestinationFinalize(destination))
        try (data as Data).write(to: url)
        return url
    }

    private func add(_ name: String, _ parts: [Part], moves: Bool = false, edit: URL? = nil) async -> PHAsset? {
        nonisolated(unsafe) var created: String?
        nonisolated(unsafe) var problem: (any Error)?
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                for part in parts {
                    let options = PHAssetResourceCreationOptions()
                    options.shouldMoveFile = moves
                    request.addResource(with: part.type, fileURL: part.url, options: options)
                }
                guard let placeholder = request.placeholderForCreatedAsset else { return }
                created = placeholder.localIdentifier
                guard let edit else { return }
                let output = PHContentEditingOutput(placeholderForCreatedAsset: placeholder)
                output.adjustmentData = PHAdjustmentData(formatIdentifier: "dk.latedeveloper.app", formatVersion: "1", data: Data("developed".utf8))
                do {
                    try FileManager.default.copyItem(at: edit, to: output.renderedContentURL(for: .heic))
                    request.contentEditingOutput = output
                } catch { problem = error }
            }
        } catch {
            say(name, error as NSError)
            return nil
        }
        if let problem { say(name, "edit: \(problem as NSError)") }
        return created.flatMap { describe(name, $0) }
    }

    @discardableResult private func describe(_ name: String, _ id: String) -> PHAsset? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            say(name, "saved, but not found")
            return nil
        }
        let kinds = PHAssetResource.assetResources(for: asset).map(\.type.rawValue)
        say(name, "ok, live \(asset.mediaSubtypes.contains(.photoLive)), \(asset.pixelWidth) x \(asset.pixelHeight), parts \(kinds)")
        return asset
    }

    private func file(_ ending: String) -> URL { .temporaryDirectory.appending(path: UUID().uuidString + ending) }

    private func say(_ name: String, _ answer: Any) {
        print("➜ PROBE \(name):", "\(answer)".replacingOccurrences(of: "\n", with: " "))
    }
}
