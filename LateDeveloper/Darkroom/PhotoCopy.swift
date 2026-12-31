import CoreLocation
import Photos
import Rules
import Synchronization
import UniformTypeIdentifiers

/// A developed copy that has all that the original has, so the user can delete the original without missing anything.
extension ApplePhotos {
    /// The untouched original goes along inside the copy, the way Photos keeps it for its own edits. "Revert to Original"
    /// brings it back, with what was cropped away. The original in the library is only read.
    func save(_ copy: Data, nextTo id: String, recipe: Recipe, mayDownload: Bool) async throws -> String? {
        guard let original = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { throw PhotoLibraryError.missing }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        // Everything that can go wrong with a file does so here, before the library is touched.
        let resources = PHAssetResource.assetResources(for: original)
        var parts: [Part] = []
        for resource in resources where [.photo, .alternatePhoto, .pairedVideo].contains(resource.type) {
            parts.append(try await Self.part(resource, in: folder, mayDownload: mayDownload))
        }
        // The video as it plays now, which the user may have edited. A Live Photo that is turned off keeps only the untouched one.
        let video = resources.first { $0.type == .fullSizePairedVideo && !Self.hasOwnEdit(original) } ?? resources.first { $0.type == .pairedVideo }
        let isLive = original.mediaSubtypes.contains(.photoLive) && video != nil
        var moving: URL?
        if isLive, let video {
            moving = parts.first { $0.type == video.type }?.url
            if moving == nil { moving = try await Self.part(video, in: folder, mayDownload: mayDownload).url }
        }
        parts += try await Self.edit(copy, video: moving, recipe, in: folder)
        let canKeepAll = PHAssetCreationRequest.supportsAssetResourceTypes(parts.map { NSNumber(value: $0.type.rawValue) })
        // Better to say that it wasn't saved than to make a still of a Live Photo.
        if isLive, !canKeepAll { throw PhotoLibraryError.notSaved }
        do {
            return try await Self.add(canKeepAll ? parts : [], copy, like: original)
        } catch where isLive && recipe.moment != nil {
            // Photos may not take a still from another moment of the video. Then the copy is an ordinary photo, with the untouched
            // Live Photo inside. The failed change left nothing behind.
            return try await Self.add(parts.filter { $0.type != .fullSizePairedVideo }, copy, like: original)
        }
    }

    /// Only for a copy that `save` made. One that the user has deleted already is no error.
    func removeCopy(_ id: String) async throws {
        guard isAllowed else { throw PhotoLibraryError.notSaved }
        guard PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).count > 0 else { return }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil))
        }
    }

    /// Adds the copy to the library, with what the user has noted about the original. Without parts it is only the developed photo.
    private static func add(_ parts: [Part], _ copy: Data, like original: PHAsset) async throws -> String? {
        let hasTwoOriginals = parts.contains { $0.type == .alternatePhoto }
        let albums = Self.albums(with: original)
        let details = original.extendedMetadata
        let id = Mutex<String?>(nil)
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            if !parts.isEmpty {
                for part in parts { request.addResource(with: part.type, fileURL: part.url, options: part.options) }
                if hasTwoOriginals { request.originalResourceChoice = original.originalResourceChoice }
            } else {
                request.addResource(with: .photo, data: copy, options: nil)
            }
            request.creationDate = original.creationDate
            request.location = original.location
            // Before that, Photos goes by what the camera noted in the file.
            if #available(iOS 27.3, macOS 27.3, *) { request.timeZone = details.timeZone }
            request.isFavorite = original.isFavorite
            request.rating = original.rating
            request.caption = details.caption
            for keyword in details.keywords { request.addKeyword(keyword) }

            guard let placeholder = request.placeholderForCreatedAsset else { return }
            id.withLock { $0 = placeholder.localIdentifier }
            for album in albums { PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray) }
            Self.addToOwnAlbum(placeholder)
        }
        return id.withLock { $0 }
    }

    private struct Part {
        var type: PHAssetResourceType
        var url: URL
        var options = PHAssetResourceCreationOptions()
    }

    /// One of the original's files, as it is.
    private static func part(_ resource: PHAssetResource, in folder: URL, mayDownload: Bool) async throws -> Part {
        let request = PHAssetResourceRequestOptions()
        request.isNetworkAccessAllowed = mayDownload
        // Photos goes by the end of the name, and turns down a file without one.
        let ending = UTType(resource.uniformTypeIdentifier)?.preferredFilenameExtension ?? URL(filePath: resource.originalFilename).pathExtension
        let part = Part(type: resource.type, url: folder.appending(path: "\(resource.type.rawValue).\(ending)"))
        do {
            try await PHAssetResourceManager.default().writeData(for: resource, toFile: part.url, options: request)
        } catch {
            throw PhotoLibraryError.unreadable
        }
        part.options.originalFilename = resource.originalFilename
        part.options.uniformTypeIdentifier = resource.uniformTypeIdentifier
        return part
    }

    /// The developed photo, and video if there is one, in the parts that Photos itself makes when a photo is edited.
    /// `PHContentEditingOutput` only has room for a photo, and only works inside the change, where a failure can no longer stop
    /// the copy from being made.
    private static func edit(_ copy: Data, video: URL?, _ recipe: Recipe, in folder: URL) async throws -> [Part] {
        let photo = folder.appending(path: "developed.heic"), note = folder.appending(path: "Adjustments.plist")
        try copy.write(to: photo)
        // The same note that Photos writes from a `PHAdjustmentData`. It turns down the parts without one, and nothing reads it.
        try PropertyListSerialization.data(fromPropertyList: [
            "adjustmentFormatIdentifier": "dk.latedeveloper.app", "adjustmentFormatVersion": "1",
            "adjustmentData": Data("developed".utf8), "adjustmentEditorBundleID": "dk.latedeveloper.app",
            "adjustmentBaseVersion": 0, "adjustmentRenderTypes": 16_384, "adjustmentTimestamp": Date.now,
        ] as [String: Any], format: .binary, options: 0).write(to: note)
        var parts = [Part(type: .fullSizePhoto, url: photo), Part(type: .adjustmentData, url: note)]
        if let video {
            let developed = folder.appending(path: "developed.mov")
            try await LiveVideo.develop(video, recipe, to: developed)
            parts.append(Part(type: .fullSizePairedVideo, url: developed))
        }
        return parts
    }

    /// The user's own albums. Not the shared ones, where others would see the copy.
    private static func albums(with original: PHAsset) -> [PHAssetCollection] {
        let albums = PHAssetCollection.fetchAssetCollectionsContaining(original, with: .album, options: nil)
        return albums.objects(at: IndexSet(integersIn: 0..<albums.count)).filter {
            $0.assetCollectionSubtype == .albumRegular && $0.canPerform(.addContent) && $0.localizedTitle != albumName
        }
    }
}
