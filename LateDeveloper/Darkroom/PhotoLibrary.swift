import CoreGraphics
import Foundation

struct LibraryPhoto: Equatable, Sendable {
    /// Only valid on this device.
    var id: String
    var taken: Date
    var latitude: Double?
    var longitude: Double?
    var isScreenshot = false
    /// A Live Photo.
    var hasVideo = false
}

/// A frame from the video of a Live Photo, upright.
struct VideoFrame: Sendable {
    /// Into the video. The same number gives the same frame again.
    var seconds: Double
    /// Seconds from the photo, below zero before it.
    var fromPhoto: Double
    var image: CGImage
}

enum PhotoLibraryError: Error {
    case missing, unreadable, notSaved
}

/// The user's photos. Reads originals and adds copies, and can't change or delete anything.
protocol PhotoLibrary: Sendable {
    /// Every photo except the app's own copies.
    func photos() async -> [LibraryPhoto]
    /// Upright, and about as large as asked for.
    func picture(of id: String, longestSide: Int, mayDownload: Bool) async throws -> CGImage
    /// Frames from around the time the photo was taken. Small, because they are only for choosing between.
    func frames(of id: String, longestSide: Int, mayDownload: Bool) async throws -> [VideoFrame]
    /// One frame, as large as the video has it.
    func frame(of id: String, at seconds: Double, mayDownload: Bool) async throws -> CGImage
    /// The file at full size, fetched from iCloud if need be.
    func original(of id: String) async throws -> Data
    /// Adds a new photo with the date and place of the original.
    func save(_ copy: Data, nextTo id: String) async throws
    /// Identities that hold across the user's devices. A photo without one is left out.
    func stableIDs(for ids: [String]) async -> [String: String]
    func ids(forStable stableIDs: [String]) async -> [String: String]
}

/// Made-up libraries have no videos.
extension PhotoLibrary {
    func frames(of id: String, longestSide: Int, mayDownload: Bool) async throws -> [VideoFrame] { [] }
    func frame(of id: String, at seconds: Double, mayDownload: Bool) async throws -> CGImage { throw PhotoLibraryError.missing }
}
