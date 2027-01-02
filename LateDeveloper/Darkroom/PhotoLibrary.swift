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
    /// The phone has no version that is large enough, so it has to be fetched.
    case inCloud
}

/// A finished photo in a file, to put on the original.
struct DevelopedPhoto: Sendable {
    var id: String
    var file: URL
    var recipe: Recipe
}

/// The user's photos. Reads originals and adds copies. It only changes an original if the user has chosen that, in a way Photos can take back,
/// and never deletes one.
/// Whether the user's own photo can be edited.
enum MayEdit: Sendable {
    case yes
    /// The user has edited it, and can't get that edit back afterwards. Photos only keeps the first version and the last.
    case overUsersEdit
    /// This app has done so already, on top of the user's edit.
    case isOverUsersEdit
    case no
}

/// How far he is with editing the originals of a find. Everything is made ready first, so Photos asks once at most.
enum Editing: Equatable, Sendable {
    /// The photo is made at full size. Counted from one.
    case developing(Int, of: Int)
    /// It is made into an edit, and so is its video.
    /// The screen says so if the one before couldn't be made ready, since he has been at it for a while then.
    case preparing(Int, of: Int, lastFailed: Bool = false)
    /// Photos has the edits. It may ask the user first, but doesn't always.
    case asking
}

/// Why a photo couldn't be made into an edit, for the log.
struct EditProblem: Error {
    var text: String

    init(_ text: String, _ cause: (any Error)? = nil) { self.text = cause.map { "\(text) (\(Self.code($0)))" } ?? text }

    /// Never the description, which may have a file name in it.
    static func name(of error: any Error) -> String { (error as? EditProblem)?.text ?? code(error) }

    private static func code(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }
}

protocol PhotoLibrary: Sendable {
    /// Whether the user lets the app see any photos. If not, there are none.
    var isAllowed: Bool { get }
    /// Every photo except the app's own copies.
    func photos() async -> [LibraryPhoto]
    /// Upright, and about as large as asked for. Without a download it fails with `inCloud` if the phone has none, or only a much smaller one.
    func picture(of id: String, longestSide: Int, mayDownload: Bool) async throws -> CGImage
    /// Frames from around the time the photo was taken. Small, because they are only for choosing between.
    func frames(of id: String, longestSide: Int, mayDownload: Bool) async throws -> [VideoFrame]
    /// One frame, as large as the video has it.
    func frame(of id: String, at seconds: Double, mayDownload: Bool) async throws -> CGImage
    /// The file at full size.
    func original(of id: String, mayDownload: Bool) async throws -> Data
    /// Adds a new photo with all that the user and the camera have noted about the original.
    /// If that is a Live Photo, so is the copy, with a video developed by the same recipe.
    /// Gives the id of the copy, or nil if it can't be found again.
    func save(_ copy: Data, nextTo id: String, recipe: Recipe, mayDownload: Bool) async throws -> String?
    /// Deletes a copy that `save` made, and nothing else. Photos asks the user first, and a no is an error.
    func removeCopy(_ id: String) async throws
    /// Whether the photo can be edited without losing something the user or the camera did to it. If not, it gets a copy.
    func mayEdit(_ id: String, mayDownload: Bool) async throws -> MayEdit
    /// Puts the developed photos on the originals, and adds them to the app's album. Photos may ask the user, once for all of them, and a no is an error.
    /// Gives the ids of those that were seen to be edited afterwards. The others couldn't be made ready, or look as they did.
    /// If the task is cancelled while Photos asks, it stops waiting for the answer. `onProblem` is told why, in words that say nothing about the photo.
    func edit(
        _ photos: [DevelopedPhoto], mayDownload: Bool, onStage: @Sendable (Editing) async -> Void, onProblem: @Sendable (String) async -> Void
    ) async throws -> Set<String>
    /// Whether what Photos shows now is an edit that `edit` made.
    func hasOwnEdit(_ id: String) async -> Bool
    /// Brings the original back, if `edit` was the last to change it. Photos asks the user first, and a no is an error.
    func undoEdit(_ id: String) async throws
    /// Adds a new photo that has no original in the library. Works without access to the user's photos.
    func add(_ copy: Data, taken: Date) async throws
    /// Identities that hold across the user's devices. A photo without one is left out.
    func stableIDs(for ids: [String]) async -> [String: String]
    func ids(forStable stableIDs: [String]) async -> [String: String]
    /// When the user last edited photos. One that is as the camera took it is left out, and so is one that only this app has edited.
    func edited(_ ids: [String]) async -> [String: Date]
}

extension PhotoLibrary {
    var isAllowed: Bool { true }
    func edited(_ ids: [String]) async -> [String: Date] { [:] }
    // Made-up libraries only take copies.
    func mayEdit(_ id: String, mayDownload: Bool) async throws -> MayEdit { .no }
    func edit(
        _ photos: [DevelopedPhoto], mayDownload: Bool, onStage: @Sendable (Editing) async -> Void, onProblem: @Sendable (String) async -> Void
    ) async throws -> Set<String> { throw PhotoLibraryError.notSaved }
    func hasOwnEdit(_ id: String) async -> Bool { false }
    func undoEdit(_ id: String) async throws { throw PhotoLibraryError.notSaved }
    // Nor have they videos.
    func frames(of id: String, longestSide: Int, mayDownload: Bool) async throws -> [VideoFrame] { [] }
    func frame(of id: String, at seconds: Double, mayDownload: Bool) async throws -> CGImage { throw PhotoLibraryError.missing }
}
