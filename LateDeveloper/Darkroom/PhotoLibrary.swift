import CoreGraphics
import Foundation
import Rules

struct LibraryPhoto: Equatable, Sendable {
    /// Only valid on this device.
    var id: String
    var taken: Date
    var latitude: Double?
    var longitude: Double?
    var isScreenshot = false
}

enum PhotoLibraryError: Error {
    case missing, unreadable, notSaved
}

/// The user's photos. Reads originals and adds copies, and can't change or delete anything.
protocol PhotoLibrary: Sendable {
    /// Whether the user lets the app see any photos. If not, there are none.
    var isAllowed: Bool { get }
    /// Every photo except the app's own copies.
    func photos() async -> [LibraryPhoto]
    /// Upright, and about as large as asked for. Without a download it fails if the phone only has a much smaller one.
    func picture(of id: String, longestSide: Int, mayDownload: Bool) async throws -> CGImage
    /// The file at full size.
    func original(of id: String, mayDownload: Bool) async throws -> Data
    /// Adds a new photo with all that the user and the camera have noted about the original.
    /// If that is a Live Photo, so is the copy, with a video developed by the same recipe.
    func save(_ copy: Data, nextTo id: String, recipe: Recipe, mayDownload: Bool) async throws
    /// Adds a new photo that has no original in the library. Works without access to the user's photos.
    func add(_ copy: Data, taken: Date) async throws
    /// Identities that hold across the user's devices. A photo without one is left out.
    func stableIDs(for ids: [String]) async -> [String: String]
    func ids(forStable stableIDs: [String]) async -> [String: String]
}

extension PhotoLibrary {
    var isAllowed: Bool { true }
}
