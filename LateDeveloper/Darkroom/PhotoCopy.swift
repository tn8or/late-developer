import CoreLocation
import Photos
import Rules
import UniformTypeIdentifiers

/// A developed copy that has all that the original has, so the user can delete the original without missing anything.
extension ApplePhotos {
    /// The untouched original goes along inside the copy, the way Photos keeps it for its own edits. "Revert to Original"
    /// brings it back, with what was cropped away. The original in the library is only read.
    func save(_ copy: Data, nextTo id: String, recipe: Recipe, mayDownload: Bool) async throws {
        guard let original = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { throw PhotoLibraryError.missing }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let resources = PHAssetResource.assetResources(for: original)
        var parts: [Part] = []
        for resource in resources where [.photo, .alternatePhoto, .pairedVideo].contains(resource.type) {
            parts.append(try await Self.part(resource, in: folder, mayDownload: mayDownload))
        }
        // The video as it plays now, which the user may have edited.
        let video = resources.first { $0.type == .fullSizePairedVideo } ?? resources.first { $0.type == .pairedVideo }
        let isLive = original.mediaSubtypes.contains(.photoLive) && video != nil
        if isLive, let video {
            let file = if let part = parts.first(where: { $0.type == video.type }) { part.url } else {
                try await Self.part(video, in: folder, mayDownload: mayDownload).url
            }
            parts += try await Self.edit(copy, video: file, recipe, in: folder)
        }
        if !PHAssetCreationRequest.supportsAssetResourceTypes(parts.map { NSNumber(value: $0.type.rawValue) }) {
            // Better to say that it wasn't saved than to make a still of a Live Photo.
            if isLive { throw PhotoLibraryError.notSaved }
            parts = []
        }
        let albums = Self.albums(with: original)
        let details = original.extendedMetadata

        nonisolated(unsafe) var problem: (any Error)?
        try await PHPhotoLibrary.shared().performChanges { [parts] in
            let request = PHAssetCreationRequest.forAsset()
            for part in parts { request.addResource(with: part.type, fileURL: part.url, options: part.options) }
            if parts.contains(where: { $0.type == .alternatePhoto }) { request.originalResourceChoice = original.originalResourceChoice }
            if parts.isEmpty {
                request.addResource(with: .photo, data: copy, options: nil)
            } else if !isLive {
                do { request.contentEditingOutput = try Self.edit(copy, of: request) } catch { problem = error }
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
            for album in albums { PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray) }
            Self.addToOwnAlbum(placeholder)
        }
        if let problem { throw problem }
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

    /// A developed Live Photo in the parts that Photos itself makes when a Live Photo is edited. `PHContentEditingOutput`
    /// only has room for a photo, and `PHLivePhotoEditingContext` only edits what is already in the library.
    private static func edit(_ copy: Data, video: URL, _ recipe: Recipe, in folder: URL) async throws -> [Part] {
        let photo = folder.appending(path: "developed.heic"), developed = folder.appending(path: "developed.mov")
        let note = folder.appending(path: "Adjustments.plist")
        try copy.write(to: photo)
        try await LiveVideo.develop(video, recipe, to: developed)
        // The same note that Photos writes from a `PHAdjustmentData`. It turns down the parts without one.
        try PropertyListSerialization.data(fromPropertyList: [
            "adjustmentFormatIdentifier": adjustment.formatIdentifier, "adjustmentFormatVersion": adjustment.formatVersion,
            "adjustmentData": adjustment.data, "adjustmentEditorBundleID": adjustment.formatIdentifier,
            "adjustmentBaseVersion": 0, "adjustmentRenderTypes": 16_384, "adjustmentTimestamp": Date.now,
        ] as [String: Any], format: .binary, options: 0).write(to: note)
        return [Part(type: .fullSizePhoto, url: photo), Part(type: .fullSizePairedVideo, url: developed), Part(type: .adjustmentData, url: note)]
    }

    /// Photos asks for some data about the edit. Nothing reads it.
    private static var adjustment: PHAdjustmentData {
        PHAdjustmentData(formatIdentifier: "dk.latedeveloper.app", formatVersion: "1", data: Data("developed".utf8))
    }

    private static func edit(_ copy: Data, of request: PHAssetCreationRequest) throws -> PHContentEditingOutput {
        guard let placeholder = request.placeholderForCreatedAsset else { throw PhotoLibraryError.notSaved }
        let output = PHContentEditingOutput(placeholderForCreatedAsset: placeholder)
        output.adjustmentData = adjustment
        try copy.write(to: try output.renderedContentURL(for: .heic))
        return output
    }

    /// The user's own albums. Not the shared ones, where others would see the copy.
    private static func albums(with original: PHAsset) -> [PHAssetCollection] {
        let albums = PHAssetCollection.fetchAssetCollectionsContaining(original, with: .album, options: nil)
        return albums.objects(at: IndexSet(integersIn: 0..<albums.count)).filter {
            $0.assetCollectionSubtype == .albumRegular && $0.canPerform(.addContent) && $0.localizedTitle != albumName
        }
    }
}
