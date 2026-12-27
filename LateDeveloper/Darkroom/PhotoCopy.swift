import CoreLocation
import Photos
import UniformTypeIdentifiers

/// A developed copy that has all that the original has, so the user can delete the original without missing anything.
extension ApplePhotos {
    /// The untouched original goes along inside the copy, the way Photos keeps it for its own edits. "Revert to Original"
    /// brings it back, with what was cropped away. The original in the library is only read.
    func save(_ copy: Data, nextTo id: String, mayDownload: Bool) async throws {
        guard let original = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { throw PhotoLibraryError.missing }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = try await Self.untouchedFiles(of: original, in: folder, mayDownload: mayDownload)
        let albums = Self.albums(with: original)
        let details = original.extendedMetadata

        nonisolated(unsafe) var problem: (any Error)?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            if files.isEmpty {
                request.addResource(with: .photo, data: copy, options: nil)
            } else {
                for file in files { request.addResource(with: file.type, fileURL: file.url, options: file.options) }
                if files.count > 1 { request.originalResourceChoice = original.originalResourceChoice }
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

    private struct File {
        var type: PHAssetResourceType
        var url: URL
        var options: PHAssetResourceCreationOptions
    }

    /// The photo as the camera made it, and its RAW version if there is one. None for a Live Photo, whose video can't follow yet.
    private static func untouchedFiles(of original: PHAsset, in folder: URL, mayDownload: Bool) async throws -> [File] {
        guard !original.mediaSubtypes.contains(.photoLive) else { return [] }
        let resources = PHAssetResource.assetResources(for: original).filter { [.photo, .alternatePhoto].contains($0.type) }
        guard PHAssetCreationRequest.supportsAssetResourceTypes(resources.map { NSNumber(value: $0.type.rawValue) }) else { return [] }
        var files: [File] = []
        for resource in resources {
            let request = PHAssetResourceRequestOptions()
            request.isNetworkAccessAllowed = mayDownload
            // Photos goes by the end of the name, and turns down a file without one.
            let ending = UTType(resource.uniformTypeIdentifier)?.preferredFilenameExtension ?? URL(filePath: resource.originalFilename).pathExtension
            let url = folder.appending(path: "\(resource.type.rawValue).\(ending)")
            do {
                try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: request)
            } catch {
                throw PhotoLibraryError.unreadable
            }
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = resource.originalFilename
            options.uniformTypeIdentifier = resource.uniformTypeIdentifier
            options.shouldMoveFile = true
            files.append(File(type: resource.type, url: url, options: options))
        }
        return files
    }

    private static func edit(_ copy: Data, of request: PHAssetCreationRequest) throws -> PHContentEditingOutput {
        guard let placeholder = request.placeholderForCreatedAsset else { throw PhotoLibraryError.notSaved }
        let output = PHContentEditingOutput(placeholderForCreatedAsset: placeholder)
        // Photos asks for some data about the edit. Nothing reads it.
        output.adjustmentData = PHAdjustmentData(formatIdentifier: "dk.latedeveloper.app", formatVersion: "1", data: Data("developed".utf8))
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
