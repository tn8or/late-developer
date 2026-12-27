import CoreLocation
import Photos
import SwiftUI

struct ApplePhotos: PhotoLibrary {
    static let albumName = "Late Developer"

    var isAllowed: Bool { Self.isAllowed }
    static var isAllowed: Bool {
        [.authorized, .limited].contains(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    func photos() async -> [LibraryPhoto] {
        guard isAllowed else { return [] }   // asking for them would ask the user
        let ownCopies = Set(Self.album().map { Self.list(PHAsset.fetchAssets(in: $0, options: nil)).map(\.localIdentifier) } ?? [])
        return Self.list(PHAsset.fetchAssets(with: .image, options: nil)).compactMap { asset in
            guard let taken = asset.creationDate, !ownCopies.contains(asset.localIdentifier) else { return nil }
            return LibraryPhoto(
                id: asset.localIdentifier, taken: taken,
                latitude: asset.location?.coordinate.latitude, longitude: asset.location?.coordinate.longitude,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot), hasVideo: asset.mediaSubtypes.contains(.photoLive)
            )
        }
    }

    func picture(of id: String, longestSide: Int, mayDownload: Bool) async throws -> CGImage {
        let asset = try Self.asset(id)
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat   // calls back exactly once
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = mayDownload
        let size = CGSize(width: longestSide, height: longestSide)
        /// Photos may answer with the small version it keeps on the phone when the photo itself is in iCloud.
        func isEnough(_ width: Int, _ height: Int) -> Bool {
            mayDownload || max(width, height) >= min(longestSide, max(asset.pixelWidth, asset.pixelHeight)) / 2
        }
        #if os(macOS)
        // Comes upright already.
        let image: CGImage? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: options) { image, _ in
                continuation.resume(returning: image?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            }
        }
        guard let image, isEnough(image.width, image.height) else { throw PhotoLibraryError.unreadable }
        return image
        #else
        let image: UIImage? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
        guard let image, isEnough(Int(image.size.width * image.scale), Int(image.size.height * image.scale)) else { throw PhotoLibraryError.unreadable }
        if image.imageOrientation == .up, let upright = image.cgImage { return upright }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let upright = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }
        guard let result = upright.cgImage else { throw PhotoLibraryError.unreadable }
        return result
        #endif
    }

    func original(of id: String, mayDownload: Bool) async throws -> Data {
        let asset = try Self.asset(id)
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.version = .current
        options.isNetworkAccessAllowed = mayDownload
        let data: Data? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
        guard let data else { throw PhotoLibraryError.unreadable }
        return data
    }

    func save(_ copy: Data, nextTo id: String) async throws {
        let original = try Self.asset(id)
        try await add(copy, taken: original.creationDate, location: original.location)
    }

    func add(_ copy: Data, taken: Date) async throws {
        if !isAllowed, await PHPhotoLibrary.requestAuthorization(for: .addOnly) != .authorized { throw PhotoLibraryError.notSaved }
        try await add(copy, taken: taken, location: nil)
    }

    /// In the app's own album, if the app may see it. Without a location, Photos reads it from the file.
    private func add(_ copy: Data, taken: Date?, location: CLLocation?) async throws {
        let isAllowed = isAllowed
        let albumID = isAllowed ? Self.album()?.localIdentifier : nil
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: copy, options: nil)
            request.creationDate = taken
            if let location { request.location = location }
            guard isAllowed else { return }
            let album = albumID
                .flatMap { PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [$0], options: nil).firstObject }
                .flatMap { PHAssetCollectionChangeRequest(for: $0) }
                ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: Self.albumName)
            if let placeholder = request.placeholderForCreatedAsset {
                album.addAssets([placeholder] as NSArray)
            }
        }
    }

    func stableIDs(for ids: [String]) async -> [String: String] {
        guard isAllowed else { return [:] }
        return PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: ids)
            .compactMapValues { try? $0.get().archivalStringValue }
    }

    func ids(forStable stableIDs: [String]) async -> [String: String] {
        guard isAllowed else { return [:] }
        let clouds = stableIDs.compactMap { stable in PHCloudIdentifier(archivalStringValue: stable).map { (stable, $0) } }
        let found = PHPhotoLibrary.shared().localIdentifierMappings(for: clouds.map(\.1))
        return Dictionary(uniqueKeysWithValues: clouds.compactMap { stable, cloud in
            (try? found[cloud]?.get()).map { (stable, $0) }
        })
    }

    private static func asset(_ id: String) throws -> PHAsset {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { throw PhotoLibraryError.missing }
        return asset
    }

    private static func album() -> PHAssetCollection? {
        let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        return albums.objects(at: IndexSet(integersIn: 0..<albums.count)).first { $0.localizedTitle == albumName }
    }

    private static func list(_ result: PHFetchResult<PHAsset>) -> [PHAsset] {
        result.objects(at: IndexSet(integersIn: 0..<result.count))
    }
}
