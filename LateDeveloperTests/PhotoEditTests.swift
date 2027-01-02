import AVFoundation
import Foundation
import ImageIO
import Photos
import Rules
import Synchronization
import Testing
@testable import LateDeveloper

/// Edits of originals, in the machine's own library. The photos are drawn, and added by the test itself.
extension ApplePhotosTests {
    @Test func anOriginalIsEditedInPlaceAndCanBeBroughtBack() async throws {
        let library = ApplePhotos(), photo = URL.temporaryDirectory.appending(path: UUID().uuidString + ".heic")
        let picture = Picture(width: 1_600, height: 1_200, rgba: (0..<1_600 * 1_200).flatMap { [UInt8($0 % 1_600 / 8), 90, 120, 255] })
        try picture.file(quality: 0.9).write(to: photo)
        let id = try await add(photo)
        #expect(try await library.mayEdit(id, mayDownload: false) == .yes)
        let file = try developedFile(photo)
        #expect(try await library.edit([DevelopedPhoto(id: id, file: file, recipe: upperPart)], mayDownload: false) == [id])

        let edited = try asset(id)
        #expect(edited.pixelWidth == 1_600 && edited.pixelHeight == 900, "Photos shows the developed picture")
        #expect(ApplePhotos.hasOwnEdit(edited))
        #expect(try await part(.photo, of: edited) == Data(contentsOf: photo), "the original is below, byte for byte")
        #expect(ApplePhotos.inOwnAlbum().contains { $0.localIdentifier == id })
        #expect(await library.photos().contains { $0.id == id }, "it is still the user's own photo, also in the album")
        // The app goes on from the untouched photo, or it would develop what is developed.
        #expect(try Picture(file: await library.original(of: id, mayDownload: false)).height == 1_200)
        let seen = try await library.picture(of: id, longestSide: 800, mayDownload: false)
        #expect(abs(Double(seen.width) / Double(seen.height) - 4.0 / 3) < 0.02)
        #expect(await library.edited([id]).isEmpty, "the user hasn't edited it")

        // Once more, which replaces the first.
        #expect(try await library.mayEdit(id, mayDownload: false) == .yes)
        #expect(try await library.edit([DevelopedPhoto(id: id, file: file, recipe: upperPart)], mayDownload: false) == [id])
        #expect(try asset(id).pixelHeight == 900)
        #expect(ApplePhotos.inOwnAlbum().count { $0.localIdentifier == id } == 1)

        try await library.undoEdit(id)
        #expect(!ApplePhotos.inOwnAlbum().contains { $0.localIdentifier == id })
        #expect(try asset(id).pixelHeight == 1_200)
        #expect(try !asset(id).hasAdjustments)
        try await library.undoEdit(id)   // nothing left to undo is no error
    }

    @Test func whatTheUserHasEditedIsEditedOnTop() async throws {
        let library = ApplePhotos(), photo = URL.temporaryDirectory.appending(path: UUID().uuidString + ".heic")
        try Picture(width: 800, height: 600, rgba: (0..<800 * 600).flatMap { [UInt8($0 % 800 / 4), 90, 120, 255] }).file(quality: 0.9).write(to: photo)
        let id = try await add(photo)
        try await editElsewhere(id, with: developedFile(photo))
        #expect(try await library.mayEdit(id, mayDownload: false) == .overUsersEdit)
        #expect(await library.edited([id]).count == 1)
        await #expect(throws: PhotoLibraryError.self, "the user's own edit isn't the app's to undo") { try await library.undoEdit(id) }

        // He sees it as the user left it.
        let seen = URL.temporaryDirectory.appending(path: UUID().uuidString + ".heic")
        try await library.original(of: id, mayDownload: false).write(to: seen)
        #expect(try Picture(file: Data(contentsOf: seen)).height == 450)
        #expect(try await library.edit([DevelopedPhoto(id: id, file: developedFile(seen), recipe: upperPart)], mayDownload: false) == [id])
        #expect(try abs(asset(id).pixelHeight - 338) <= 1)
        #expect(try ApplePhotos.hasOwnEdit(asset(id)))
        #expect(try await library.mayEdit(id, mayDownload: false) == .isOverUsersEdit)
        #expect(await !library.photos().contains { $0.id == id }, "never suggested again")

        try await library.undoEdit(id)
        #expect(try asset(id).pixelHeight == 600, "the camera's photo")
    }

    /// A copy is a Live Photo that carries an edit, as one that the user has edited.
    @Test func aLivePhotoTheUserHasEditedStaysOne() async throws {
        let library = ApplePhotos(), (first, photo, _) = try await addLivePhoto()
        let id = try #require(try await library.save(developed(photo), nextTo: first, recipe: upperPart, mayDownload: false))
        #expect(try asset(id).pixelHeight == 480)
        #expect(try await library.mayEdit(id, mayDownload: false) == .overUsersEdit)
        let seen = URL.temporaryDirectory.appending(path: UUID().uuidString + ".heic")
        try await library.original(of: id, mayDownload: false).write(to: seen)
        #expect(try await library.edit([DevelopedPhoto(id: id, file: developedFile(seen), recipe: upperPart)], mayDownload: false) == [id])
        let edited = try asset(id)
        #expect(edited.mediaSubtypes.contains(.photoLive) && edited.pixelHeight == 360)
        #expect(await livePhoto(edited) != nil, "Photos can play it")
        let movie = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        try await part(.fullSizePairedVideo, of: edited).write(to: movie)
        let frame = try Picture(await videoFrame(in: movie, at: 0.5))
        #expect(abs(Double(frame.width) / Double(frame.height) - 4.0 / 3) < 0.03, "the video is made from the edited one too")
    }

    /// The camera stores the blurred background of a portrait as an edit. Here the "blur" is a lower picture.
    @Test(arguments: ["com.apple.camera", "com.apple.mobileslideshow"]) func aPortraitIsOnlyTheUsersEditIfTheyMadeIt(editor: String) async throws {
        var library = ApplePhotos()
        let photo = URL.temporaryDirectory.appending(path: UUID().uuidString + ".heic")
        try Picture(width: 800, height: 600, rgba: (0..<800 * 600).flatMap { [UInt8($0 % 800 / 4), 90, 120, 255] }).file(quality: 0.9).write(to: photo)
        let file = try developedFile(photo), id = try await add(photo, editedBy: editor, as: file)
        #expect(try asset(id).hasAdjustments && asset(id).pixelHeight == 450)
        #expect(try await ApplePhotos.editor(of: asset(id), mayDownload: false) == editor)
        #expect(try await library.mayEdit(id, mayDownload: false) == .overUsersEdit, "it isn't a portrait")

        library.isPortrait = { _ in true }
        let isByCamera = editor == "com.apple.camera"
        #expect(try await library.mayEdit(id, mayDownload: false) == (isByCamera ? .yes : .overUsersEdit))
        #expect(try await library.edit([DevelopedPhoto(id: id, file: file, recipe: upperPart)], mayDownload: false) == [id])
        #expect(try ApplePhotos.isOverUsersEdit(asset(id)) != isByCamera)
        #expect(try ApplePhotos.hasOwnEdit(asset(id)))
        #expect(try await part(.photo, of: asset(id)) == Data(contentsOf: photo), "the untouched photo is still below")
        try await library.undoEdit(id)
        #expect(try asset(id).pixelHeight == 600)
    }

    /// Stored on its side, as from an iPhone held upright, and stored upright.
    @Test(arguments: [true, false]) func aLivePhotoEditedInPlaceStaysOne(isOnItsSide: Bool) async throws {
        let library = ApplePhotos(), (id, photo, video) = try await addLivePhoto(isOnItsSide: isOnItsSide, hasHDR: true)
        #expect(try asset(id).pixelHeight == 640)
        let file = try developedFile(photo)
        #expect(try await library.edit([DevelopedPhoto(id: id, file: file, recipe: upperPart)], mayDownload: false) == [id])

        let edited = try asset(id)
        #expect(edited.mediaSubtypes.contains(.photoLive))
        #expect(edited.pixelWidth == 480 && edited.pixelHeight == 480)
        #expect(await livePhoto(edited) != nil, "Photos can play it")
        #expect(try await part(.photo, of: edited) == Data(contentsOf: photo))
        #expect(try await part(.pairedVideo, of: edited) == Data(contentsOf: video))

        // Dark at the top and lighter further down.
        let shown = try await part(.fullSizePhoto, of: edited), still = try Picture(file: shown)
        #expect(try !HDRLayer.layers(of: #require(CGImageSourceCreateWithData(shown as CFData, nil))).isEmpty, "it is still bright")
        #expect(still.width == 480 && still.height == 480)
        #expect(colour(still, 0.1)[0] < 60 && colour(still, 0.9)[0] > 110, "\(colour(still, 0.1)) \(colour(still, 0.9))")
        // Red at the top and blue at the bottom.
        let movie = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        try await part(.fullSizePairedVideo, of: edited).write(to: movie)
        let frame = try Picture(await videoFrame(in: movie, at: 0.5))
        #expect(frame.width == frame.height)
        // Two thirds down, now that the lowest quarter is gone.
        #expect(colour(frame, 0.6)[0] > 150 && colour(frame, 0.75)[2] > 150, "\(colour(frame, 0.6)) \(colour(frame, 0.75))")
        let names = AVMetadataItem.metadataItems(
            from: try await AVURLAsset(url: movie).load(.metadata), filteredByIdentifier: .quickTimeMetadataContentIdentifier
        )
        #expect(try await names.first?.load(.stringValue) == livePhotoName(in: shown), "they name each other")
        #expect(try await AVURLAsset(url: movie).loadTracks(withMediaType: .audio).count == 1)

        // The app still sees the untouched video.
        #expect(try await library.frame(of: id, at: 0.5, mayDownload: false).height == 320)

        try await library.undoEdit(id)
        let reverted = try asset(id)
        #expect(reverted.mediaSubtypes.contains(.photoLive) && reverted.pixelHeight == 640)
    }

    /// As many as in a series that stood still.
    @Test func aSeriesOfLivePhotosIsEditedInOneGo() async throws {
        var photos: [DevelopedPhoto] = []
        for number in 0..<8 {
            let (id, photo, _) = try await addLivePhoto(isOnItsSide: number % 2 == 0, hasHDR: true)
            photos.append(DevelopedPhoto(id: id, file: try developedFile(photo), recipe: upperPart))
        }
        let problems = Mutex<[String]>([]), last = Mutex<Editing?>(nil), start = ContinuousClock.now
        let edited = try await ApplePhotos().edit(photos, mayDownload: true) { stage in
            last.withLock { $0 = stage }
        } onProblem: { problem in
            problems.withLock { $0.append(problem) }
        }
        print("Edited \(edited.count) Live Photos in \(start.duration(to: .now))")
        #expect(problems.withLock { $0 }.isEmpty)
        #expect(edited == Set(photos.map(\.id)))
        #expect(last.withLock { $0 } == .asking)
        for photo in photos { #expect(try ApplePhotos.hasOwnEdit(asset(photo.id))) }
    }

    /// Photos never finished these on a real Mac. 1 is how it hands over most.
    @Test(arguments: [0, 1] as [Float], [true, false]) func aLivePhotoWithExtraTracksIsEdited(volume: Float, areOn: Bool) async throws {
        var library = ApplePhotos()
        library.volume = volume
        let (id, photo, video) = try await addLivePhoto(isOnItsSide: true, extraTracks: 4, areOn: areOn)
        #expect(await kind(ofVideo: video).components(separatedBy: "auxv").count == 5)
        let problems = Mutex<[String]>([]), start = ContinuousClock.now
        let edited = try await library.edit([DevelopedPhoto(id: id, file: developedFile(photo), recipe: upperPart)], mayDownload: false) { _ in
        } onProblem: { problem in
            problems.withLock { $0.append(problem) }
        }
        #expect(problems.withLock { $0 } == [])
        #expect(edited == [id])
        #expect(start.duration(to: .now) < .seconds(20), "it was given up once")

        let now = try asset(id)
        #expect(now.mediaSubtypes.contains(.photoLive) && now.pixelWidth == 480 && now.pixelHeight == 480)
        #expect(await livePhoto(now) != nil, "Photos can play it")
        #expect(try await part(.pairedVideo, of: now) == Data(contentsOf: video), "the original is below, byte for byte")
        let movie = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        try await part(.fullSizePairedVideo, of: now).write(to: movie)
        let result = AVURLAsset(url: movie), frame = try Picture(await videoFrame(in: movie, at: 0.5))
        #expect(frame.width == frame.height)
        #expect(colour(frame, 0.6)[0] > 150 && colour(frame, 0.75)[2] > 150, "\(colour(frame, 0.6)) \(colour(frame, 0.75))")
        // Photos wrote the ones that are off itself, with sound that can't be heard.
        #expect(try await result.loadTracks(withMediaType: .audio).count == (areOn && volume == 0 ? 0 : 1))
        let names = AVMetadataItem.metadataItems(from: try await result.load(.metadata), filteredByIdentifier: .quickTimeMetadataContentIdentifier)
        #expect(try await names.first?.load(.stringValue) == livePhotoName(in: part(.fullSizePhoto, of: now)), "they name each other")

        try await library.undoEdit(id)
        #expect(try asset(id).mediaSubtypes.contains(.photoLive) && asset(id).pixelHeight == 640)
    }

    /// The app writes their videos itself, and each has to end up with its own photo.
    @Test func aSeriesWithExtraTracksIsEditedInOneGo() async throws {
        var photos: [DevelopedPhoto] = []
        for areOn in [true, true, false, true] {
            let (id, photo, _) = try await addLivePhoto(isOnItsSide: true, extraTracks: 2, areOn: areOn)
            photos.append(DevelopedPhoto(id: id, file: try developedFile(photo), recipe: upperPart))
        }
        let problems = Mutex<[String]>([])
        let edited = try await ApplePhotos().edit(photos, mayDownload: false) { _ in } onProblem: { problem in problems.withLock { $0.append(problem) } }
        #expect(problems.withLock { $0 } == [])
        #expect(edited == Set(photos.map(\.id)))
        for photo in photos { #expect(await livePhoto(try asset(photo.id)) != nil) }
    }

    @Test func itIsSaidThatTheOneBeforeWasGivenUp() async throws {
        let photo = URL.temporaryDirectory.appending(path: UUID().uuidString + ".heic")
        try Picture(width: 800, height: 600, rgba: (0..<800 * 600).flatMap { [UInt8($0 % 800 / 4), 90, 120, 255] }).file(quality: 0.9).write(to: photo)
        let ids = [try await add(photo), try await add(photo)], file = try developedFile(photo), stages = Mutex<[Editing]>([])
        let photos = (["missing"] + ids).map { DevelopedPhoto(id: $0, file: file, recipe: upperPart) }
        #expect(try await ApplePhotos().edit(photos, mayDownload: false) { stage in stages.withLock { $0.append(stage) } } == Set(ids))
        #expect(stages.withLock { $0 } == [.preparing(1, of: 3), .preparing(2, of: 3, lastFailed: true), .preparing(3, of: 3), .asking])
    }

    /// What the log says about a video that stood still.
    @Test func theLogSaysWhatKindOfVideoItIs() async throws {
        let (id, _, _) = try await addLivePhoto(isOnItsSide: true)
        let file = try await ApplePhotos.video(of: id, mayDownload: false)
        let text = await kind(ofVideo: file)
        #expect(text.contains("vide avc1 320x240") && text.contains("soun") && text.contains("meta"), "\(text)")
        #expect(await kind(ofVideo: URL.temporaryDirectory.appending(path: "none.mov")) == "unreadable")
    }

    /// "Hold the camera still" may use a frame of the video instead of the photo.
    @Test func aLivePhotoEditedToAnotherMomentStaysOne() async throws {
        let (id, photo, video) = try await addLivePhoto(isOnItsSide: true)
        var recipe = upperPart
        recipe.moment = 0.25
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".heic")
        try Renderer(Picture(await videoFrame(in: video, at: 0.25)), recipe).picture()
            .file(detailsFrom: Data(contentsOf: photo), quality: 0.9).write(to: file)
        #expect(try await ApplePhotos().edit([DevelopedPhoto(id: id, file: file, recipe: recipe)], mayDownload: false) == [id])
        let edited = try asset(id)
        #expect(edited.mediaSubtypes.contains(.photoLive))
        #expect(edited.pixelWidth == 240 && edited.pixelHeight == 240)
        #expect(await livePhoto(edited) != nil, "Photos can play it")
    }

    private func colour(_ picture: Picture, _ down: Double) -> [UInt8] {
        let start = (Int(Double(picture.height) * down) * picture.width + picture.width / 2) * 4
        return Array(picture.rgba[start..<start + 3])
    }

    private func asset(_ id: String) throws -> PHAsset {
        try #require(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject)
    }

    /// A photo that comes with an edit, and the note that Photos keeps about it.
    private func add(_ photo: URL, editedBy editor: String, as edited: URL) async throws -> String {
        let note = URL.temporaryDirectory.appending(path: UUID().uuidString + ".plist")
        try PropertyListSerialization.data(fromPropertyList: [
            "adjustmentFormatIdentifier": "com.apple.photo", "adjustmentFormatVersion": "1.5", "adjustmentData": Data("blur".utf8),
            "adjustmentEditorBundleID": editor, "adjustmentBaseVersion": 0, "adjustmentRenderTypes": 16_384, "adjustmentTimestamp": Date.now,
        ] as [String: Any], format: .binary, options: 0).write(to: note)
        nonisolated(unsafe) var created: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: photo, options: nil)
            request.addResource(with: .fullSizePhoto, fileURL: edited, options: nil)
            request.addResource(with: .adjustmentData, fileURL: note, options: nil)
            created = request.placeholderForCreatedAsset?.localIdentifier
        }
        return try #require(created)
    }

    private func developedFile(_ photo: URL) throws -> URL {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".heic")
        try developed(photo).write(to: file)
        return file
    }

    /// The way another app would.
    private func editElsewhere(_ id: String, with file: URL) async throws {
        let asset = try asset(id)
        nonisolated(unsafe) let output: PHContentEditingOutput = try await withCheckedThrowingContinuation { done in
            asset.requestContentEditingInput(with: nil) { input, _ in
                guard let input else { return done.resume(throwing: PhotoLibraryError.unreadable) }
                nonisolated(unsafe) let output = PHContentEditingOutput(contentEditingInput: input)
                done.resume(returning: output)
            }
        }
        output.adjustmentData = PHAdjustmentData(formatIdentifier: "test", formatVersion: "1", data: Data("mine".utf8))
        try FileManager.default.copyItem(at: file, to: output.renderedContentURL(for: .heic))
        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: asset).contentEditingOutput = output }
    }
}
