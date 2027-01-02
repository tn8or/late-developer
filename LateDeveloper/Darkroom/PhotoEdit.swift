import AVFoundation
import CoreImage
import Photos
import Rules
import Synchronization

/// Puts the developed photo on the user's own photo, as an edit. Photos keeps the untouched one, and "Revert to Original" brings it back.
/// Only done when the user has asked for it, see `Saving`.
extension ApplePhotos {
    /// Not the name that the copies carry, because there the app made the whole photo.
    private static let format = "dk.latedeveloper.app.original"

    /// The same, when the user had edited the photo already.
    private static let formatOverUsersEdit = format + ".on-edit"

    /// Whether what Photos shows now is this app's edit of the user's own photo. Then the app looks at the photo below it,
    /// or it would develop what is developed already.
    static func hasOwnEdit(_ asset: PHAsset) -> Bool {
        asset.hasAdjustments && [format, formatOverUsersEdit].contains(asset.adjustmentFormatIdentifier)
    }

    func hasOwnEdit(_ id: String) async -> Bool {
        guard isAllowed, let asset = try? Self.asset(id) else { return false }
        return Self.hasOwnEdit(asset)
    }

    /// Then the photo below is the camera's, and not the one that was developed.
    static func isOverUsersEdit(_ asset: PHAsset) -> Bool { asset.hasAdjustments && asset.adjustmentFormatIdentifier == formatOverUsersEdit }

    func mayEdit(_ id: String, mayDownload: Bool) async throws -> MayEdit {
        guard isAllowed, let asset = try? Self.asset(id) else { return .no }
        return try await mayEdit(asset, mayDownload: mayDownload)
    }

    /// A portrait is as the camera made it until the user edits it: the camera stores the blurred background as an edit,
    /// and the user can turn it on again in Photos.
    private func mayEdit(_ asset: PHAsset, mayDownload: Bool) async throws -> MayEdit {
        guard asset.canPerform(.content) else { return .no }
        if Self.isOverUsersEdit(asset) { return .isOverUsersEdit }
        if !asset.hasAdjustments || Self.hasOwnEdit(asset) { return .yes }
        guard isPortrait(asset) else { return .overUsersEdit }
        return try await Self.editor(of: asset, mayDownload: mayDownload) == "com.apple.camera" ? .yes : .overUsersEdit
    }

    /// The app that made the edit, from the note that Photos keeps with it. An edit in Photos itself has another name than one by the camera.
    /// An error if it can't be read right now, which says nothing about who made it.
    static func editor(of asset: PHAsset, mayDownload: Bool) async throws -> String? {
        guard let part = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .adjustmentData }) else { return nil }
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".plist")
        defer { try? FileManager.default.removeItem(at: file) }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = mayDownload
        let isWritten: Bool = await withCheckedContinuation { continuation in
            let once = Once(continuation)
            PHAssetResourceManager.default().writeData(for: part, toFile: file, options: options) { once.resume($0 == nil) }
            Task {
                try? await Task.sleep(for: .seconds(60))   // it is small
                once.resume(false)
            }
        }
        guard isWritten else { throw PhotoLibraryError.unreadable }
        let note = try? PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any]
        return note?["adjustmentEditorBundleID"] as? String
    }

    /// All in one change, because Photos asks the user about each change.
    func edit(
        _ photos: [DevelopedPhoto], mayDownload: Bool,
        onStage: @Sendable (Editing) async -> Void = { _ in }, onProblem: @Sendable (String) async -> Void = { _ in }
    ) async throws -> Set<String> {
        var ready: [Ready] = [], failedInARow = 0
        for (index, photo) in photos.enumerated() {
            try Task.checkCancellation()
            // Each may have been waited for, and the others would most likely go the same way.
            if failedInARow == 2 { break }
            await onStage(.preparing(index + 1, of: photos.count, lastFailed: failedInARow > 0))
            do {
                let asset = try Self.asset(photo.id), answer = try await mayEdit(asset, mayDownload: mayDownload)
                guard [.yes, .overUsersEdit].contains(answer) else { throw PhotoLibraryError.notSaved }
                let format = answer == .yes ? Self.format : Self.formatOverUsersEdit
                ready.append(try await Self.ready(photo, asset, format, mayDownload: mayDownload, volume: volume))
                failedInARow = 0
            } catch {
                failedInARow += 1
                await onProblem(EditProblem.name(of: error))
            }
        }
        try Task.checkCancellation()
        let edits = ready
        if edits.isEmpty { return [] }
        await onStage(.asking)
        try await Self.untilCancelled {
            try await PHPhotoLibrary.shared().performChanges {
                for edit in edits { PHAssetChangeRequest(for: edit.asset).contentEditingOutput = edit.output }
            }
        }
        var seen: [PHAsset] = []
        for edit in edits {
            if let asset = await Self.edited(edit.asset.localIdentifier) { seen.append(asset) } else { await onProblem("Photos said yes, but the edit isn't there") }
        }
        await Self.addOriginalsToOwnAlbum(seen)
        return Set(seen.map(\.localIdentifier))
    }

    /// The photo as it is now, or nil if the app's edit isn't there although Photos said that all went well.
    /// One that had an edit by the app before would pass either way.
    private static func edited(_ id: String) async -> PHAsset? {
        for _ in 0..<20 {
            if let asset = try? asset(id), hasOwnEdit(asset) { return asset }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }

    /// Photos can't be told to stop asking, so if the task is cancelled, the change is left behind and nobody waits for it.
    private static func untilCancelled(_ change: @escaping @Sendable () async throws -> Void) async throws {
        let giveUp = Mutex<(@Sendable () -> Void)?>(nil)
        let problem: (any Error)? = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<(any Error)?, Never>) in
                let once = Once(continuation)
                giveUp.withLock { $0 = { once.resume(CancellationError()) } }
                if Task.isCancelled { once.resume(CancellationError()) }
                Task {
                    do {
                        try await change()
                        once.resume(nil)
                    } catch {
                        once.resume(error)
                    }
                }
            }
        } onCancel: {
            giveUp.withLock { $0 }?()
        }
        if let problem { throw problem }
    }

    func undoEdit(_ id: String) async throws {
        guard isAllowed else { throw PhotoLibraryError.notSaved }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject, asset.hasAdjustments else { return }
        // The user has done more to it since, and that would be lost.
        guard Self.hasOwnEdit(asset) else { throw PhotoLibraryError.notSaved }
        // Photos can only go back to an original that is on this device.
        for part in PHAssetResource.assetResources(for: asset) where [.photo, .alternatePhoto, .pairedVideo].contains(part.type) {
            try await Self.fetch(part)
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest(for: asset).revertAssetContentToOriginal()
            Self.removeFromOwnAlbum(asset)
        }
    }

    /// Handed over once and used in one place, which the compiler can't see.
    private struct Ready: @unchecked Sendable {
        var asset: PHAsset
        var output: PHContentEditingOutput
    }

    private struct Input: @unchecked Sendable {
        var input: PHContentEditingInput?
        var problem: (any Error)?
    }

    private static func ready(_ photo: DevelopedPhoto, _ asset: PHAsset, _ format: String, mayDownload: Bool, volume: Float?) async throws -> Ready {
        let answer = await input(for: asset, mayDownload: mayDownload)
        guard let input = answer.input else { throw EditProblem("Photos didn't hand over the original", answer.problem) }
        if !asset.mediaSubtypes.contains(.photoLive) {
            let output = Self.output(for: input, format)
            try FileManager.default.copyItem(at: photo.file, to: output.renderedContentURL(for: .heic))
            return Ready(asset: asset, output: output)
        }
        let movie = try? await video(of: asset.localIdentifier, mayDownload: mayDownload)
        defer { if let movie { try? FileManager.default.removeItem(at: movie) } }
        var problem: EditProblem?
        if let movie, await hasExtraPictures(movie) {
            // Photos would only stand still, so don't wait for it.
        } else {
            let output = Self.output(for: input, format)
            do {
                try await develop(input, photo, to: output, volume: volume)
                return Ready(asset: asset, output: output)
            } catch let first as EditProblem {
                problem = first
            }
        }
        // What was given up may still be written to, so this gets files of its own.
        let output = Self.output(for: input, format)
        do {
            guard let movie else { throw EditProblem("the video isn't on this device") }
            try await developWithOwnVideo(input, photo, movie, to: output, volume: volume)
            return Ready(asset: asset, output: output)
        } catch let again as EditProblem {
            let video = if let movie { await kind(ofVideo: movie) } else { "unknown" }
            throw EditProblem("\(problem.map { $0.text + ", and then " } ?? "")\(again.text), video \(video)")
        }
    }

    /// Photos never finishes a Live Photo if its video has extra tracks (`auxv`) that are switched on: it goes through all the pictures,
    /// and then stands still (seen on macOS 27.3). Newer iPhones keep what is sky, skin and people there, sometimes switched on and sometimes not.
    private static func hasExtraPictures(_ movie: URL) async -> Bool {
        for track in (try? await AVURLAsset(url: movie).loadTracks(withMediaType: AVMediaType("auxv"))) ?? [] {
            if (try? await track.load(.isEnabled)) == true { return true }
        }
        return false
    }

    private static func output(for input: PHContentEditingInput, _ format: String) -> PHContentEditingOutput {
        let output = PHContentEditingOutput(contentEditingInput: input)
        output.adjustmentData = PHAdjustmentData(formatIdentifier: format, formatVersion: "1", data: Data("developed".utf8))
        return output
    }

    /// Photos stands still in the same way without sound, also when the extra tracks are switched off.
    /// Almost no sound can't be heard either, and is enough to get it going.
    static func volume(_ volume: Float) -> Float { volume == 0 ? 0.001 : volume }

    private static func input(for asset: PHAsset, mayDownload: Bool) async -> Input {
        let options = PHContentEditingInputRequestOptions()
        options.isNetworkAccessAllowed = mayDownload
        // With a yes Photos hands over the untouched photo, and otherwise what it shows now, with the user's edit.
        options.canHandleAdjustmentData = { $0.formatIdentifier == format }
        let movement = Movement()
        options.progressHandler = { _, _ in movement.moved() }
        return await withCheckedContinuation { continuation in
            let once = Once(continuation)
            let request = asset.requestContentEditingInput(with: options) { input, info in
                once.resume(Input(input: input, problem: info[PHContentEditingInputErrorKey] as? any Error))
            }
            Task {
                // As with pictures, there may never be an answer.
                await movement.standsStill(for: .seconds(60))
                if once.resume(Input(problem: EditProblem("no answer"))) { asset.cancelContentEditingInputRequest(request) }
            }
        }
    }

    /// The photo is developed already. The video gets the same recipe, one frame at a time.
    private static func develop(
        _ input: PHContentEditingInput, _ photo: DevelopedPhoto, to output: PHContentEditingOutput, volume: Float?
    ) async throws {
        // Better not at all than to make a still of a Live Photo.
        guard let live = PHLivePhotoEditingContext(livePhotoEditingInput: input) else { throw EditProblem("not taken for a Live Photo") }
        let before = volume ?? live.audioVolume
        live.audioVolume = Self.volume(before)
        guard let still = CIImage(contentsOf: photo.file) else { throw PhotoLibraryError.unreadable }
        let recipe = photo.recipe, drawing = CIContext(), movement = Movement()
        // The pictures come upright, also when the camera stored them on their side.
        let width = live.fullSizeImage.oriented(live.orientation).extent.width, length = live.duration.seconds
        let sizes = [live.fullSizeImage, still].map { "\(Int($0.extent.width))x\(Int($0.extent.height))" }.joined(separator: " to ")
        let seen = Mutex((frames: 0, photos: 0, last: 0.0))   // for the log, to tell where it stood still
        live.frameProcessor = { frame, _ in
            movement.moved()
            seen.withLock {
                if frame.type == .photo { $0.photos += 1 } else { $0.frames += 1; $0.last = frame.time.seconds }
            }
            if frame.type == .photo { return still }
            // If only one of the photo and the video is stored on its side, Photos makes the video smaller than the pictures it hands over,
            // and would cut off the rest.
            let scale = width * frame.renderScale / frame.image.extent.width
            let picture = LiveVideo.developed(frame.image, recipe, drawing)
            return abs(scale - 1) < 0.01 ? picture : picture?.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let problem: EditProblem? = await withCheckedContinuation { continuation in
            let once = Once(continuation)
            live.saveLivePhoto(to: output, options: nil) { isSaved, error in
                once.resume(isSaved ? nil : EditProblem("the Live Photo wasn't saved", error))
            }
            Task {
                // After the last picture there is little left to do, and there is another way.
                await movement.standsStill(for: .seconds(20))
                if seen.withLock({ $0.last < length - 0.2 }) { await movement.standsStill(for: .seconds(60)) }
                let (frames, photos, last) = seen.withLock { $0 }
                once.resume(EditProblem(String(
                    format: "the Live Photo stood still after %d frames, %.1f of %.1f s, photo %d times, volume %.3f, %@%@",
                    frames, last, length, photos, before, sizes, recipe.moment == nil ? "" : ", another moment"
                )))
            }
        }
        if let problem {
            live.cancel()   // it may only stand still
            throw problem
        }
        guard let video = livePhotoName(in: try Data(contentsOf: output.renderedContentURL)) else { throw EditProblem("the Live Photo has no name") }
        try write(photo, namedAfter: video, to: output)
    }

    /// Photos has written the still as a JPEG without HDR, so ours takes its place. It has to name the video that was made with it.
    private static func write(_ photo: DevelopedPhoto, namedAfter video: String, to output: PHContentEditingOutput) throws {
        let ours = try Data(contentsOf: photo.file), asItIs = Recipe(balance: .none, style: .none)
        try Picture(file: ours).file(detailsFrom: ours, recipe: asItIs, video: video, quality: 0.95).write(to: output.renderedContentURL(for: .heic))
    }

    /// The app writes the video itself, as it does for a copy. Photos doesn't say where it wants a video, only where it wants the photo.
    /// But it puts its own next to the photo, so let it begin, stop it as soon as the file is there, and put ours in its place.
    private static func developWithOwnVideo(
        _ input: PHContentEditingInput, _ photo: DevelopedPhoto, _ movie: URL, to output: PHContentEditingOutput, volume: Float?
    ) async throws {
        guard let live = PHLivePhotoEditingContext(livePhotoEditingInput: input) else { throw EditProblem("not taken for a Live Photo") }
        let details = (try? await AVURLAsset(url: movie).load(.metadata)) ?? []
        let named = AVMetadataItem.metadataItems(from: details, filteredByIdentifier: .quickTimeMetadataContentIdentifier).first
        guard let name = try? await named?.load(.stringValue) else { throw EditProblem("the video has no name") }

        let ours = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: ours) }
        do {
            try await LiveVideo.develop(movie, photo.recipe, to: ours, hasSound: (volume ?? live.audioVolume) > 0)
        } catch {
            try Task.checkCancellation()
            throw EditProblem("the app couldn't write the video", error)
        }
        let place = try await placeForVideo(live, output)
        try? FileManager.default.removeItem(at: place)
        try FileManager.default.moveItem(at: ours, to: place)
        try write(photo, namedAfter: name, to: output)
    }

    /// Where Photos wants the video of this edit. Nothing is there anymore, and Photos has let go of it.
    private static func placeForVideo(_ live: PHLivePhotoEditingContext, _ output: PHContentEditingOutput) async throws -> URL {
        let folder = output.renderedContentURL.deletingLastPathComponent()
        func videos() -> Set<URL> {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            return Set(files.filter { $0.pathExtension.lowercased() == "mov" })
        }
        // Other edits have theirs in the same folder.
        let others = videos(), isOver = Mutex(false)
        live.frameProcessor = { frame, _ in frame.image }
        live.saveLivePhoto(to: output, options: nil) { _, _ in isOver.withLock { $0 = true } }
        defer { live.cancel() }
        var place: URL?
        for _ in 0..<3_000 {   // a minute
            place = videos().subtracting(others).first
            if place != nil || isOver.withLock({ $0 }) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        guard let place = place ?? videos().subtracting(others).first else { throw EditProblem("Photos never began the video") }
        live.cancel()
        // It removes what it had begun, and that must not be ours.
        for _ in 0..<500 {   // ten seconds
            if isOver.withLock({ $0 }), !FileManager.default.fileExists(atPath: place.path) { return place }
            try await Task.sleep(for: .milliseconds(20))
        }
        // It may have been done before it was stopped, and then the file is left.
        guard isOver.withLock({ $0 }) else { throw EditProblem("Photos didn't let go of the video") }
        return place
    }

    /// Brings a file to this device, where Photos keeps it.
    private static func fetch(_ part: PHAssetResource) async throws {
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            PHAssetResourceManager.default().requestData(for: part, options: options) { _ in } completionHandler: { error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            }
        }
    }
}
