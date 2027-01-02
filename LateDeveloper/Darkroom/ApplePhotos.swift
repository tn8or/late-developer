import Photos
import SwiftUI

/// The copies that were saved while the app couldn't see the library, and so couldn't put them in its album.
struct LooseCopies {
    var key = "copiesOutsideTheAlbum"

    var ids: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
        nonmutating set { UserDefaults.standard.set(newValue.sorted(), forKey: key) }
    }
}

struct ApplePhotos: PhotoLibrary {
    static let albumName = "Late Developer"
    var looseCopies = LooseCopies()
    /// Tests can't make one that Photos knows as a portrait.
    var isPortrait: @Sendable (PHAsset) -> Bool = { $0.mediaSubtypes.contains(.photoDepthEffect) }

    /// How loud a Live Photo is when Photos hands it over, if the tests say so.
    var volume: Float?

    var isAllowed: Bool { Self.isAllowed }
    static var isAllowed: Bool {
        [.authorized, .limited].contains(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    func photos() async -> [LibraryPhoto] {
        guard isAllowed else { return [] }   // asking for them would ask the user
        await collectLooseCopies()
        // Originals that the app has edited are there too, but they are still the user's own.
        let inAlbum = Self.inOwnAlbum().filter { !Self.hasOwnEdit($0) }.map(\.localIdentifier)
        let ownCopies = looseCopies.ids.union(inAlbum)
        return Self.list(PHAsset.fetchAssets(with: .image, options: nil)).compactMap { asset in
            // What was developed can no longer be seen without the app's own edit, so he has no more to do there than with a copy.
            guard let taken = asset.creationDate, !ownCopies.contains(asset.localIdentifier), !Self.isOverUsersEdit(asset) else { return nil }
            return LibraryPhoto(
                id: asset.localIdentifier, taken: taken,
                latitude: asset.location?.coordinate.latitude, longitude: asset.location?.coordinate.longitude,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot), hasVideo: asset.mediaSubtypes.contains(.photoLive)
            )
        }
    }

    func edited(_ ids: [String]) async -> [String: Date] {
        guard isAllowed, !ids.isEmpty else { return [:] }
        // The date also moves when a photo becomes a favourite, so on its own it doesn't say that the picture has changed.
        let changed = Self.list(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)).filter { $0.hasAdjustments && !Self.hasOwnEdit($0) }
        return Dictionary(changed.compactMap { asset in asset.modificationDate.map { (asset.localIdentifier, $0) } }) { first, _ in first }
    }

    func picture(of id: String, longestSide: Int, mayDownload: Bool) async throws -> CGImage {
        let asset = try Self.asset(id)
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat   // calls back exactly once
        options.resizeMode = .fast
        options.version = Self.hasOwnEdit(asset) ? .unadjusted : .current
        options.isNetworkAccessAllowed = mayDownload
        let size = CGSize(width: longestSide, height: longestSide)
        /// Photos may answer with the small version it keeps on the phone when the photo itself is in iCloud.
        func isEnough(_ width: Int, _ height: Int) -> Bool {
            mayDownload || max(width, height) >= min(longestSide, max(asset.pixelWidth, asset.pixelHeight)) / 2
        }
        #if os(macOS)
        // Comes upright already.
        let answer: Answer<CGImage> = await Self.answer(inTime: mayDownload) { once in
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: options) { image, info in
                once.resume(Answer(image: image?.cgImage(forProposedRect: nil, context: nil, hints: nil), isInCloud: Self.isInCloud(info)))
            }
        }
        guard let image = answer.image else { throw answer.isInCloud ? PhotoLibraryError.inCloud : .unreadable }
        guard isEnough(image.width, image.height) else { throw PhotoLibraryError.inCloud }
        return image
        #else
        let answer: Answer<UIImage> = await Self.answer(inTime: mayDownload) { once in
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: options) { image, info in
                once.resume(Answer(image: image, isInCloud: Self.isInCloud(info)))
            }
        }
        guard let image = answer.image else { throw answer.isInCloud ? PhotoLibraryError.inCloud : .unreadable }
        guard isEnough(Int(image.size.width * image.scale), Int(image.size.height * image.scale)) else { throw PhotoLibraryError.inCloud }
        if image.imageOrientation == .up, let upright = image.cgImage { return upright }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let upright = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }
        guard let result = upright.cgImage else { throw PhotoLibraryError.unreadable }
        return result
        #endif
    }

    private struct Answer<Image: Sendable>: Sendable {
        var image: Image?
        var isInCloud: Bool
    }

    private static func isInCloud(_ info: [AnyHashable: Any]?) -> Bool { info?[PHImageResultIsInCloudKey] as? Bool ?? false }

    /// What Photos answers. Now and then it never does when it has to fetch a photo, and then this gives up after a while.
    private static func answer<Image: Sendable>(inTime: Bool, _ ask: (Once<Answer<Image>>) -> PHImageRequestID) async -> Answer<Image> {
        await withCheckedContinuation { continuation in
            let once = Once(continuation)
            let request = ask(once)
            guard inTime else { return }
            Task {
                try? await Task.sleep(for: .seconds(60))
                if once.resume(Answer(image: nil, isInCloud: true)) { PHImageManager.default().cancelImageRequest(request) }
            }
        }
    }

    func original(of id: String, mayDownload: Bool) async throws -> Data {
        let asset = try Self.asset(id)
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.version = Self.hasOwnEdit(asset) ? .unadjusted : .current
        options.isNetworkAccessAllowed = mayDownload
        let movement = Movement()
        options.progressHandler = { _, _, _, _ in movement.moved() }
        let data: Data? = await withCheckedContinuation { continuation in
            let once = Once(continuation)
            let request = PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                once.resume(data)
            }
            Task {
                // As with pictures, there may never be an answer.
                await movement.standsStill(for: .seconds(120))
                if once.resume(nil) { PHImageManager.default().cancelImageRequest(request) }
            }
        }
        guard let data else { throw PhotoLibraryError.unreadable }
        return data
    }

    func add(_ copy: Data, taken: Date) async throws {
        if !isAllowed, await PHPhotoLibrary.requestAuthorization(for: .addOnly) != .authorized { throw PhotoLibraryError.notSaved }
        let isAllowed = isAllowed, looseCopies = looseCopies
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: copy, options: nil)
            request.creationDate = taken   // Photos reads the place from the file
            guard let placeholder = request.placeholderForCreatedAsset else { return }
            if isAllowed { Self.addToOwnAlbum(placeholder) } else { looseCopies.ids.insert(placeholder.localIdentifier) }
        }
    }

    /// Puts them in the album, now that the app can see them.
    private func collectLooseCopies() async {
        let ids = looseCopies.ids
        guard !ids.isEmpty else { return }
        let found = Self.list(PHAsset.fetchAssets(withLocalIdentifiers: Array(ids), options: nil))
        if !found.isEmpty {
            do { try await PHPhotoLibrary.shared().performChanges { Self.addToOwnAlbum(found) } } catch { return }
        }
        // If the user has only chosen some photos, the others may still be there.
        let seesAll = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized
        looseCopies.ids = seesAll ? [] : ids.subtracting(found.map(\.localIdentifier))
    }

    /// Only inside a change to the library.
    static func addToOwnAlbum(_ photo: PHObject) { addToOwnAlbum([photo]) }
    private static func addToOwnAlbum(_ photos: [PHObject]) {
        let album = album().flatMap { PHAssetCollectionChangeRequest(for: $0) }
            ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
        album.addAssets(photos as NSArray)
    }

    static func inOwnAlbum() -> [PHAsset] { album().map { list(PHAsset.fetchAssets(in: $0, options: nil)) } ?? [] }

    /// So that the user can find them again. They are edited all the same if this fails.
    static func addOriginalsToOwnAlbum(_ photos: [PHAsset]) async {
        let there = Set(inOwnAlbum().map(\.localIdentifier)), new = photos.filter { !there.contains($0.localIdentifier) }
        if !new.isEmpty { try? await PHPhotoLibrary.shared().performChanges { addToOwnAlbum(new) } }
    }

    /// Only inside a change to the library.
    static func removeFromOwnAlbum(_ photo: PHAsset) {
        if let album = album() { PHAssetCollectionChangeRequest(for: album)?.removeAssets([photo] as NSArray) }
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

    static func asset(_ id: String) throws -> PHAsset {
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
