import CoreGraphics
import Foundation
import ImageIO
import Rules

/// Photos that were shared to the app and aren't in the library, as far as it can tell. Each has a private copy
/// that is left out of backups. To the darkroom they are photos like any other, with an id that starts with "shared:".
struct SharedPhotos: PhotoLibrary {
    private static let prefix = "shared:"
    private let library: any PhotoLibrary
    private let folder: URL

    init(library: any PhotoLibrary, folder: URL) throws {
        self.library = library
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    /// Makes a private copy, and gives its id.
    func take(_ photo: Data) throws -> String {
        let id = Self.prefix + UUID().uuidString
        try photo.write(to: file(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return id
    }

    /// Deletes the private copies that nobody needs any more.
    func clear(except needed: Set<String>) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !needed.contains(Self.prefix + name) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    // MARK: PhotoLibrary

    var isAllowed: Bool { library.isAllowed }
    func photos() async -> [LibraryPhoto] { await library.photos() }
    func edited(_ ids: [String]) async -> [String: Date] { await library.edited(ids.filter { !isShared($0) }) }

    func picture(of id: String, longestSide: Int, mayDownload: Bool) async throws -> CGImage {
        guard isShared(id) else { return try await library.picture(of: id, longestSide: longestSide, mayDownload: mayDownload) }
        guard let picture = thumbnail(of: file(id), longestSide: longestSide) else { throw PhotoLibraryError.unreadable }
        return picture
    }

    func frames(of id: String, longestSide: Int, mayDownload: Bool) async throws -> [VideoFrame] {
        if isShared(id) { return [] }
        return try await library.frames(of: id, longestSide: longestSide, mayDownload: mayDownload)
    }

    func frame(of id: String, at seconds: Double, mayDownload: Bool) async throws -> CGImage {
        if isShared(id) { throw PhotoLibraryError.missing }
        return try await library.frame(of: id, at: seconds, mayDownload: mayDownload)
    }

    func original(of id: String, mayDownload: Bool) async throws -> Data {
        guard isShared(id) else { return try await library.original(of: id, mayDownload: mayDownload) }
        guard let data = try? Data(contentsOf: file(id)) else { throw PhotoLibraryError.missing }
        return data
    }

    func save(_ copy: Data, nextTo id: String, recipe: Recipe, mayDownload: Bool) async throws -> String? {
        guard isShared(id) else { return try await library.save(copy, nextTo: id, recipe: recipe, mayDownload: mayDownload) }
        let shared = (try? FileManager.default.attributesOfItem(atPath: file(id).path))?[.creationDate] as? Date
        try await library.add(copy, taken: dateTaken(of: try await original(of: id, mayDownload: false)) ?? shared ?? .now)
        return nil
    }

    /// A private copy isn't the user's own photo.
    func mayEdit(_ id: String, mayDownload: Bool) async throws -> MayEdit {
        if isShared(id) { return .no }
        return try await library.mayEdit(id, mayDownload: mayDownload)
    }

    func edit(
        _ photos: [DevelopedPhoto], mayDownload: Bool, onStage: @Sendable (Editing) async -> Void, onProblem: @Sendable (String) async -> Void
    ) async throws -> Set<String> {
        try await library.edit(photos.filter { !isShared($0.id) }, mayDownload: mayDownload, onStage: onStage, onProblem: onProblem)
    }
    func hasOwnEdit(_ id: String) async -> Bool { isShared(id) ? false : await library.hasOwnEdit(id) }
    func undoEdit(_ id: String) async throws { try await library.undoEdit(id) }

    func removeCopy(_ id: String) async throws { try await library.removeCopy(id) }

    func add(_ copy: Data, taken: Date) async throws { try await library.add(copy, taken: taken) }

    func stableIDs(for ids: [String]) async -> [String: String] {
        let shared = ids.filter(isShared)
        let others = await library.stableIDs(for: ids.filter { !isShared($0) })
        return others.merging(shared.map { ($0, $0) }) { $1 }
    }

    func ids(forStable stableIDs: [String]) async -> [String: String] {
        let shared = stableIDs.filter { isShared($0) && FileManager.default.fileExists(atPath: file($0).path) }
        let others = await library.ids(forStable: stableIDs.filter { !isShared($0) })
        return others.merging(shared.map { ($0, $0) }) { $1 }
    }

    private func isShared(_ id: String) -> Bool { id.hasPrefix(Self.prefix) }
    private func file(_ id: String) -> URL { folder.appending(path: String(id.dropFirst(Self.prefix.count))) }
}

/// When the camera says the photo was taken. Without a time zone in the file it is read as the phone's own.
func dateTaken(of photo: Data) -> Date? {
    guard let source = CGImageSourceCreateWithData(photo as CFData, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
          let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String
    else { return nil }
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.dateFormat = "yyyy:MM:dd HH:mm:ssxxx"
    if let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String, let date = format.date(from: text + offset) { return date }
    format.dateFormat = "yyyy:MM:dd HH:mm:ss"
    return format.date(from: text)
}
