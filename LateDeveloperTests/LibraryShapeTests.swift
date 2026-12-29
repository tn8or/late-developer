import CoreGraphics
import Foundation
import Photos
import Rules
import Testing
@testable import LateDeveloper

private struct FixedLibrary: PhotoLibrary {
    var all: [LibraryPhoto]

    func photos() async -> [LibraryPhoto] { all }
    func picture(of id: String, longestSide: Int, mayDownload: Bool) async throws -> CGImage { throw PhotoLibraryError.unreadable }
    func original(of id: String, mayDownload: Bool) async throws -> Data { throw PhotoLibraryError.unreadable }
    func save(_ copy: Data, nextTo id: String, recipe: Recipe, mayDownload: Bool) async throws -> String? { nil }
    func removeCopy(_ id: String) async throws {}
    func add(_ copy: Data, taken: Date) async throws {}
    func stableIDs(for ids: [String]) async -> [String: String] { [:] }
    func ids(forStable stableIDs: [String]) async -> [String: String] { [:] }
}

/// Goes away with the measuring (LATE-84).
struct LibraryShapeTests {
    private let library = FixedLibrary(all: (0..<400).map {
        LibraryPhoto(id: "\($0)", taken: Date(timeIntervalSince1970: 1_700_000_000 + Double($0) * 86_400), latitude: 55, longitude: 10, isScreenshot: $0 == 0)
    })

    private func darkroom() throws -> Darkroom {
        try Darkroom(folder: .temporaryDirectory.appending(path: UUID().uuidString), library: library, eyes: VisionEyes())
    }

    /// Only a few photos have been looked at in a new app, and the summary shouldn't have to wait.
    @Test func measuresTheWholeLibraryAlsoWhatHasNotBeenLookedAt() async throws {
        let photos = try await darkroom().libraryFacts()
        #expect(photos.count == 400)
        #expect(photos.filter(\.isScreenshot).count == 1)
        let shape = LibraryShape(photos, platform: .mac, app: "1.0", clock: { 0 })
        #expect(shape[.photos] == "301-1000")
        #expect(shape[.usualPlaces] == "1")
    }

    @Test @MainActor func measuresNothingWithoutAccess() async throws {
        let refused = DarkroomModel(darkroom: try darkroom(), access: { .denied })
        #expect(await refused.libraryFacts().isEmpty)
        let allowed = DarkroomModel(darkroom: try darkroom(), access: { .authorized })
        #expect(await allowed.libraryFacts().count == 400)
    }
}
