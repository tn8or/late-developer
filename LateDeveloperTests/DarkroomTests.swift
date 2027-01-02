import CoreGraphics
import CoreLocation
import CoreVideo
import Foundation
import ImageIO
import Photos
import Rules
import Synchronization
import Testing
import UniformTypeIdentifiers
import Vision
@testable import LateDeveloper

private let noon = Date(timeIntervalSince1970: 1_798_286_400)   // 26 December 2026, 12:00 UTC
private func tempFolder() -> URL { .temporaryDirectory.appending(path: UUID().uuidString) }

private func isLeftOutOfBackup(_ file: URL) throws -> Bool {
    #if os(macOS)
    // A sandboxed Mac app can set the mark but is always told that it isn't there, so look for the mark itself.
    return getxattr(file.path, "com.apple.metadata:com_apple_backup_excludeItem", nil, 0, 0, 0) > 0
    #else
    return try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    #endif
}

/// Red rises from left to right and green from top to bottom, shifted by `seed`. Dark, so there is always something to develop.
private func testPicture(width: Int = 400, height: Int = 300, seed: Int = 0) -> Picture {
    let blue = UInt8(60 + seed % 50)
    return TestPictures.shared.picture("\(width) x \(height), \(blue)", width, height) { x, y in
        (UInt8(x * 130 / width + seed % 50), UInt8(y * 130 / height), blue)
    }
}

/// Each picture is drawn once, and pixel by pixel in place. The tests ask for the same few thousands of times,
/// and without this, drawing them took most of the time on a machine that builds for debugging.
private final class TestPictures: Sendable {
    static let shared = TestPictures()
    private let drawn = Mutex<[String: Picture]>([:])
    private let files = Mutex<[String: Data]>([:])

    func picture(_ name: String, _ width: Int, _ height: Int, _ colour: (Int, Int) -> (UInt8, UInt8, UInt8)) -> Picture {
        if let known = drawn.withLock({ $0[name] }) { return known }
        let pixels = [UInt8](unsafeUninitializedCapacity: width * height * 4) { buffer, count in
            var i = 0, y = 0
            while y < height {
                var x = 0
                while x < width {
                    (buffer[i], buffer[i + 1], buffer[i + 2]) = colour(x, y)
                    buffer[i + 3] = 255
                    i += 4
                    x += 1
                }
                y += 1
            }
            count = i
        }
        let picture = Picture(width: width, height: height, rgba: pixels)
        drawn.withLock { $0[name] = picture }
        return picture
    }

    func file(_ name: String, of picture: Picture) throws -> Data {
        if let known = files.withLock({ $0[name] }) { return known }
        let file = try picture.file(quality: 0.9)
        files.withLock { $0[name] = file }
        return file
    }
}

/// Overlapping blocks with clear edges. `smear` is how many pixels the camera moved sideways.
private func blocks(smear: Int, width: Int = 512, height: Int = 384) -> Picture {
    var random = SeededRandom(seed: 7)
    func number(_ limit: Int) -> Int { random.nextIndex(limit) }
    var grey = [Int](repeating: 120, count: width * height)
    for _ in 0..<300 {
        let left = number(width), top = number(height), light = number(220)
        let right = min(width, left + 10 + number(60)), bottom = min(height, top + 10 + number(60))
        for y in top..<bottom { for x in left..<right { grey[y * width + x] = light } }
    }
    var pixels: [UInt8] = []
    for y in 0..<height {
        for x in 0..<width {
            let end = min(width, x + smear)
            let light = UInt8(grey[(y * width + x)..<(y * width + end)].reduce(0, +) / (end - x))
            pixels += [light, light, light, 255]
        }
    }
    return Picture(width: width, height: height, rgba: pixels)
}

/// Small squares, light and dark in turn.
private func untidyPicture() -> Picture {
    TestPictures.shared.picture("untidy", 400, 300) { x, y in
        let grey: UInt8 = (x / 4 + y / 4) % 2 == 0 ? 80 : 160
        return (grey, grey, grey)
    }
}

/// Light and dark enough, and grey, so there is hardly anything to do.
private func finePicture() -> Picture {
    TestPictures.shared.picture("fine", 400, 300) { x, _ in
        let grey = UInt8(x < 200 ? 20 + x * 120 / 200 : 140 + (x - 200) * 110 / 200)
        return (grey, grey, grey)
    }
}

private actor FakeLibrary: PhotoLibrary {
    /// These would come out almost as they are.
    private var fine: Set<String> = []
    func set(fine: Set<String>) { self.fine = fine }
    var all: [LibraryPhoto]
    var unreadable: Set<String> = []
    /// Only a small version of these is on the phone.
    var inCloud: Set<String> = []
    /// Not even a small version of these is on the phone.
    var onlyInCloud: Set<String> = []
    var downloads = 0
    var fetched: Set<String> = []
    var saved: [(copy: Data, id: String)] = []
    /// Photos that show the same as another one. All the others are then different.
    let twins: [String: String]?
    var added: [(copy: Data, taken: Date)] = []
    /// Runs once, while the darkroom waits for the next lookup of ids.
    private var duringLookup: (@Sendable () async -> Void)?

    let isUntidy: Bool
    /// What the photos show, if it matters, and the frames of their videos.
    let shown: Picture?
    let video: [(seconds: Double, picture: Picture)]
    var looks = 0

    init(
        _ all: [LibraryPhoto], twins: [String: String]? = nil, isUntidy: Bool = false,
        picture: Picture? = nil, video: [(seconds: Double, picture: Picture)] = []
    ) {
        self.all = all
        self.twins = twins
        self.isUntidy = isUntidy
        shown = picture
        self.video = video
    }

    func set(unreadable: Set<String>) { self.unreadable = unreadable }
    func set(inCloud: Set<String>) { self.inCloud = inCloud }
    func set(onlyInCloud: Set<String>) { self.onlyInCloud = onlyInCloud }
    func set(duringLookup: @escaping @Sendable () async -> Void) { self.duringLookup = duringLookup }
    func delete(_ ids: Set<String>) { all.removeAll { ids.contains($0.id) } }

    func take(_ photos: [LibraryPhoto]) { all += photos }
    private var edits: [String: Date] = [:]
    func edit(_ id: String, at time: Date) { edits[id] = time }
    func edited(_ ids: [String]) -> [String: Date] { edits.filter { ids.contains($0.key) } }

    func photos() -> [LibraryPhoto] { all }
    /// Every time somebody asked for a picture, also in vain.
    private(set) var tries: [String] = []
    func picture(of id: String, longestSide: Int, mayDownload: Bool) throws -> CGImage {
        tries.append(id)
        if longestSide > 512 || onlyInCloud.contains(id) { try fetch(id, mayDownload) }
        if unreadable.contains(id) { throw PhotoLibraryError.unreadable }
        looks += 1
        if fine.contains(id) { return try finePicture().image() }
        if let shown { return try shown.image() }
        if let twins { return try testPicture(width: 400 + Int(fingerprint(twins[id] ?? id) % 1_000)).image() }
        return try (isUntidy ? untidyPicture() : testPicture(seed: Int(fingerprint(id) % 50))).image()
    }
    private func fetch(_ id: String, _ mayDownload: Bool) throws {
        guard inCloud.contains(id) || onlyInCloud.contains(id) else { return }
        if !mayDownload { throw PhotoLibraryError.inCloud }
        downloads += 1
        fetched.insert(id)
    }
    func original(of id: String, mayDownload: Bool) throws -> Data {
        try fetch(id, mayDownload)
        if unreadable.contains(id) { throw PhotoLibraryError.unreadable }
        return try TestPictures.shared.file(isUntidy ? "untidy" : "original", of: isUntidy ? untidyPicture() : testPicture(width: 800, height: 600))
    }
    /// How many times somebody asked for a video, also in vain.
    private(set) var videoTries = 0
    func frames(of id: String, longestSide: Int, mayDownload: Bool) throws -> [VideoFrame] {
        videoTries += 1
        try fetch(id, mayDownload)
        // Taken a second and a half into the video.
        return try video.map { VideoFrame(seconds: $0.seconds, fromPhoto: $0.seconds - 1.5, image: try $0.picture.image()) }
    }
    func frame(of id: String, at seconds: Double, mayDownload: Bool) throws -> CGImage {
        try fetch(id, mayDownload)
        guard let frame = video.first(where: { $0.seconds == seconds }) else { throw PhotoLibraryError.unreadable }
        return try frame.picture.image()
    }
    private var isFull = false
    func set(isFull: Bool) { self.isFull = isFull }
    func save(_ copy: Data, nextTo id: String, recipe: Recipe, mayDownload: Bool) throws -> String? {
        if isFull { throw CocoaError(.fileWriteOutOfSpace, userInfo: [NSFilePathErrorKey: "Ida on the beach.heic"]) }
        saved.append((copy, id))
        return "copy:\(id)"
    }
    private(set) var removed: [String] = []
    private var keepsCopies = false
    /// The user says no when Photos asks whether the copy may go.
    func refuseToRemove() { keepsCopies = true }
    func removeCopy(_ id: String) throws {
        if keepsCopies { throw PhotoLibraryError.notSaved }
        removed.append(id)
    }
    /// Each time Photos would have asked the user, with the ids of the photos it was about.
    private(set) var asked: [Set<String>] = []
    private(set) var originals: [String: Data] = [:]
    private var saysNo = false
    private var cannotEdit: Set<String> = []
    func refuseEdits() { saysNo = true }
    func set(cannotEdit: Set<String>) { self.cannotEdit = cannotEdit }
    private var cannotTell: Set<String> = []
    func set(cannotTell: Set<String>) { self.cannotTell = cannotTell }
    private var usersEdits: Set<String> = []
    func set(usersEdits: Set<String>) { self.usersEdits = usersEdits }
    func mayEdit(_ id: String, mayDownload: Bool) throws -> MayEdit {
        if cannotTell.contains(id) { throw PhotoLibraryError.unreadable }
        return cannotEdit.contains(id) ? .no : usersEdits.contains(id) ? .overUsersEdit : .yes
    }
    /// These can't be made into edits.
    private var notReady: Set<String> = []
    func set(notReady: Set<String>) { self.notReady = notReady }
    /// Runs after the user has said yes, before the darkroom hears of it.
    private var afterYes: (@Sendable () async -> Void)?
    func set(afterYes: @escaping @Sendable () async -> Void) { self.afterYes = afterYes }
    func edit(
        _ photos: [DevelopedPhoto], mayDownload: Bool, onStage: @Sendable (Editing) async -> Void, onProblem: @Sendable (String) async -> Void
    ) async throws -> Set<String> {
        for number in 1...photos.count { await onStage(.preparing(number, of: photos.count)) }
        let photos = photos.filter { !notReady.contains($0.id) }
        if photos.isEmpty {
            await onProblem("notLive")
            return []
        }
        await onStage(.asking)
        asked.append(Set(photos.map(\.id)))
        if neverAnswers { try await Task.sleep(for: .seconds(600)) }
        if saysNo { throw PhotoLibraryError.notSaved }
        for photo in photos { originals[photo.id] = try Data(contentsOf: photo.file) }
        await afterYes?()
        return Set(photos.map(\.id))
    }
    /// The question never comes up, or is never answered.
    private var neverAnswers = false
    func neverAnswer() { neverAnswers = true }
    func hasOwnEdit(_ id: String) -> Bool { originals[id] != nil }
    func undoEdit(_ id: String) throws {
        if saysNo { throw PhotoLibraryError.notSaved }
        originals[id] = nil
    }
    func add(_ copy: Data, taken: Date) { added.append((copy, taken)) }
    func stableIDs(for ids: [String]) -> [String: String] { Dictionary(uniqueKeysWithValues: ids.map { ($0, "cloud:\($0)") }) }
    func ids(forStable stableIDs: [String]) async -> [String: String] {
        let run = duringLookup
        duringLookup = nil
        await run?()
        let here = Set(all.map(\.id))
        return Dictionary(uniqueKeysWithValues: stableIDs.map { ($0, String($0.dropFirst(6))) }.filter { here.contains($0.1) })
    }
}

private actor FakeConnection {
    var isFree = false
    func set(isFree: Bool) { self.isFree = isFree }
}

private struct FakeEyes: PhotoEyes {
    var horizon: Double?
    func glance(at image: CGImage) -> Glance { Glance(score: 0.5, isDocument: false) }
    func closerLook(at image: CGImage) -> CloserLook { CloserLook(description: [Float(image.width)]) }
    func scene(in image: CGImage) -> SceneFacts { SceneFacts(width: Double(image.width), height: Double(image.height), horizon: horizon) }
    func depth(in image: CGImage) -> Depth? { nil }
}

/// Sees a pet in the middle of every photo, with a garden far behind it.
private struct PetEyes: PhotoEyes {
    /// Can't tell how far away things are in a shaken photo.
    var needsSharp = false
    func glance(at image: CGImage) -> Glance { Glance(score: 0.5, isDocument: false) }
    func closerLook(at image: CGImage) -> CloserLook { CloserLook() }
    func scene(in image: CGImage) -> SceneFacts {
        SceneFacts(width: Double(image.width), height: Double(image.height), subject: Box(x: 0.3, y: 0.35, width: 0.4, height: 0.5))
    }
    func depth(in image: CGImage) -> Depth? {
        if needsSharp, let picture = try? Picture(image), Shaken.chance(in: picture) > 0.5 { return nil }
        return Depth(width: 80, height: 60, answer: (0..<80 * 60).map { i in
            (24...55).contains(i % 80) && (21...50).contains(i / 80) ? 1 : Float(i / 80) * 0.4 / 60
        })
    }
}

/// Sees something large in a photo that leans 4 degrees clockwise. Knows from the green, which rises from top to bottom,
/// when the photo has been turned level, and then sees `again`.
private struct LeaningEyes: PhotoEyes {
    var again: Box?

    func glance(at image: CGImage) -> Glance { FakeEyes().glance(at: image) }
    func closerLook(at image: CGImage) -> CloserLook { FakeEyes().closerLook(at: image) }
    func scene(in image: CGImage) throws -> SceneFacts {
        let picture = try Picture(image)
        func green(_ share: Double) -> Int {
            Int(picture.rgba[(picture.height / 2 * picture.width + Int(share * Double(picture.width))) * 4 + 1])
        }
        let rise = green(0.9) - green(0.1)
        var scene = SceneFacts(width: Double(picture.width), height: Double(picture.height))
        if abs(rise) < 3 {
            scene.subject = Box(x: 0.05, y: 0.1, width: 0.9, height: 0.8)
            scene.upright = 4
        } else if rise > 0 {
            scene.subject = again
        }
        return scene
    }
    func depth(in image: CGImage) -> Depth? { nil }
}

private final class TestClock: Sendable {
    private let stored: Mutex<Date>
    init(_ time: Date) { stored = Mutex(time) }
    var time: Date {
        get { stored.withLock { $0 } }
        set { stored.withLock { $0 = newValue } }
    }
}

private final class Choice: Sendable {
    let freedom = Mutex(Freedom.classic)
    let saving = Mutex(Saving.edit)
}

private struct SlowEyes: PhotoEyes {
    let clock: TestClock
    var seconds = 0.0
    var closer = 0.0

    func glance(at image: CGImage) -> Glance {
        clock.time += seconds
        return FakeEyes().glance(at: image)
    }
    func closerLook(at image: CGImage) -> CloserLook {
        clock.time += closer
        return FakeEyes().closerLook(at: image)
    }
    func scene(in image: CGImage) -> SceneFacts { FakeEyes().scene(in: image) }
    func depth(in image: CGImage) -> Depth? { nil }
}

/// Twenty days at home and a trip with six photos.
private func library() -> [LibraryPhoto] {
    let home = (0..<20).map { LibraryPhoto(id: "home-\($0)", taken: noon - Double(200 - $0) * 86_400, latitude: 55.68, longitude: 12.57) }
    let trip = (0..<6).map { LibraryPhoto(id: "trip-\($0)", taken: noon - 100 * 86_400 + Double($0) * 28_800, latitude: 57.72, longitude: 10.58) }
    return home + trip
}

/// One at a time: the simulator's HEIC codec waits for itself forever when several pictures are written at once.
/// In the app there is only one darkroom.
@Suite(.serialized, .timeLimit(.minutes(3)))
struct DarkroomTests {
    @Test func aTurnedCroppedAndBlurredPhotoIsSavedStraight() throws {
        try BeforeAndAfterTests.expectStraight(Picture(file: BeforeAndAfterTests.developed().file(quality: 0.9)))
    }

    /// The photo lies on its side in the file, as when an iPhone is held upright.
    @Test func hdrFollowsTheCropIntoTheCopy() throws {
        let plain = NSMutableData()
        let writer = try #require(CGImageDestinationCreateWithData(plain, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(writer, try testPicture(width: 800, height: 600).image(), [kCGImagePropertyOrientation: 6] as CFDictionary)
        // Bright only where the upright photo has its top left quarter: the bottom left of the file.
        let layer = Data((0..<300).flatMap { y in (0..<400).map { x in x < 200 && y >= 150 ? UInt8(200) : 0 } })
        let reading = CGImageMetadataCreateMutable()
        let space = "http://ns.apple.com/HDRGainMap/1.0/" as CFString
        #expect(CGImageMetadataRegisterNamespaceForPrefix(reading, space, "HDRGainMap" as CFString, nil))
        #expect(CGImageMetadataSetValueWithPath(reading, nil, "HDRGainMap:HDRGainMapVersion" as CFString, 65_536 as CFNumber))
        CGImageDestinationAddAuxiliaryDataInfo(writer, kCGImageAuxiliaryDataTypeHDRGainMap, [
            kCGImageAuxiliaryDataInfoData: layer, kCGImageAuxiliaryDataInfoMetadata: reading,
            kCGImageAuxiliaryDataInfoDataDescription: [
                kCGImagePropertyWidth: 400, kCGImagePropertyHeight: 300, kCGImagePropertyBytesPerRow: 400,
                kCGImagePropertyPixelFormat: Int(kCVPixelFormatType_OneComponent8),
            ],
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(writer))
        let original = plain as Data

        // The top half of the photo.
        let recipe = Recipe(balance: .none, style: StyleName.muted.style, crop: Crop(x: 0, y: 0, width: 1, height: 0.5, angle: 0))
        let copy = try Renderer(Picture(file: original), recipe).picture().file(detailsFrom: original, recipe: recipe, quality: 0.9)
        let source = try #require(CGImageSourceCreateWithData(copy as CFData, nil))
        let info = try #require(CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap) as? [CFString: Any])
        let about = try #require(info[kCGImageAuxiliaryDataInfoDataDescription] as? [CFString: Any])
        #expect(about[kCGImagePropertyWidth] as? Int == 300 && about[kCGImagePropertyHeight] as? Int == 200)
        #expect(info[kCGImageAuxiliaryDataInfoMetadata] != nil)
        let row = try #require(about[kCGImagePropertyBytesPerRow] as? Int)
        let grey = [UInt8](try #require(info[kCGImageAuxiliaryDataInfoData] as? Data))
        #expect(grey[100 * row + 50] > 180 && grey[100 * row + 250] < 20, "bright to the left, dark to the right")
        #expect(grey[190 * row + 50] > 180, "all the way down, because the rest is cropped away")
    }

    @Test func fillsTheBufferAndStops() async throws {
        let darkroom = try Darkroom(folder: tempFolder(), library: FakeLibrary(library()), eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let suggestions = await darkroom.suggestions
        #expect(suggestions.count == Proposals.maxWaiting)
        #expect(suggestions.allSatisfy { $0.isReady(now: Int64(noon.timeIntervalSince1970)) })
        #expect(suggestions.contains { $0.kind == .trip })
        #expect(await darkroom.progress == .init(looked: 26, photos: 26))

        let photos = suggestions.flatMap(\.photos).map(\.photo)
        #expect(Set(photos).count == photos.count, "a photo is suggested once")
        for suggestion in suggestions {
            #expect(Set(suggestion.photos.map { $0.recipe?.style.name }).count == 1, "a series has one look")
            for photo in suggestion.photos {
                let preview = try Picture(file: Data(contentsOf: await darkroom.preview(of: photo.photo, in: suggestion)))
                #expect(preview.width > 0)
            }
        }
    }

    private func suggested(_ darkroom: Darkroom) async -> Set<String> {
        Set(await darkroom.suggestions.flatMap(\.photos).map { String($0.photo.dropFirst(6)) })
    }

    @Test func aCopyThatWouldLookTheSameIsNotSuggested() async throws {
        let library = FakeLibrary((0..<6).map { LibraryPhoto(id: "\($0)", taken: noon - Double(100 + $0 * 9) * 86_400) })
        await library.set(fine: ["3", "4", "5"])
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        let account = await darkroom.work()
        #expect(await suggested(darkroom) == ["0", "1", "2"])
        #expect(account.contains("left out 3 that would look the same"))
        #expect(await !darkroom.work().contains("left out"), "not tried again")
        #expect(await darkroom.oneMoreRound() == .nothing)
    }

    @Test func aSeriesDoesWithoutWhatWouldLookTheSame() async throws {
        let library = FakeLibrary(library())
        await library.set(fine: ["trip-1", "trip-4"])
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        #expect(trip.photos.count >= Proposals.seriesMin)
        #expect(await suggested(darkroom).isDisjoint(with: ["trip-1", "trip-4"]))
    }

    @Test func smallChangesAreWelcomeWhenTheOriginalIsEdited() async throws {
        let library = FakeLibrary([LibraryPhoto(id: "a", taken: noon - 100 * 86_400)]), choice = Choice()
        await library.set(fine: ["a"])
        let darkroom = try Darkroom(
            folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon }, saving: { choice.saving.withLock { $0 } }
        )
        await darkroom.work()
        #expect(await suggested(darkroom) == ["a"])
        choice.saving.withLock { $0 = .copy }
        await darkroom.work()
        #expect(await suggested(darkroom).isEmpty, "the user wants copies now")
        choice.saving.withLock { $0 = .edit }
        await darkroom.work()
        #expect(await suggested(darkroom) == ["a"])
    }

    @Test func whatTheUserTakesBackIsShownWhateverItLooksLike() async throws {
        let library = FakeLibrary([LibraryPhoto(id: "a", taken: noon - 100 * 86_400)]), choice = Choice()
        await library.set(fine: ["a"])
        let darkroom = try Darkroom(
            folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon }, saving: { choice.saving.withLock { $0 } }
        )
        await darkroom.work()
        let id = try #require(await darkroom.suggestions.first).id
        try await darkroom.show(id)
        try await darkroom.decide(id, keep: [])
        choice.saving.withLock { $0 = .copy }
        try await darkroom.undo(id)
        await darkroom.work()
        #expect(await darkroom.suggestions.first { $0.id == id }?.isReady(now: Int64(noon.timeIntervalSince1970)) == true)
    }

    @Test func aTripKeepsItsColoursWhenTheUserLikesBlackAndWhite() async throws {
        let folder = tempFolder()
        var store = try DarkroomStore(folder: folder)
        try store.learn(Taste(weights: ["style.mono": 0.3, "style.muted": -0.3, "style.vivid": -0.3, "style.warm": -0.3, "style.cool": -0.3]))
        let darkroom = try Darkroom(folder: folder, library: FakeLibrary(library()), eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        let styles = trip.photos.compactMap { $0.recipe?.style.name }
        #expect(styles.count { $0 == "mono" } == max(styles.count / 4, 1), "\(styles)")
        #expect(Set(styles).count == 2, "\(styles)")
    }

    @Test func theSameThingIsOnlyInASeriesOnce() async throws {
        // Sixteen hours apart, so only the pictures tell.
        for twins in [[:], ["trip-3": "trip-1"]] {
            let library = FakeLibrary(library(), twins: twins)
            let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon })
            await darkroom.work()
            let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
            #expect(trip.photos.count == 6 - twins.count)
            #expect(trip.photos.contains { $0.photo == "cloud:trip-1" } != trip.photos.contains { $0.photo == "cloud:trip-3" } || twins.isEmpty)
        }
    }

    @Test func aTripIsLookedAtWholeBeforeTheRestOfTheLibrary() async throws {
        // Enough to begin planning before everything has been seen.
        let days = (0..<1_000).map { LibraryPhoto(id: "day-\($0)", taken: noon - Double(1_300 - $0) * 86_400, latitude: 55.68, longitude: 12.57) }
        let trip = (0..<40).map { LibraryPhoto(id: "trip-\($0)", taken: noon - 100 * 86_400 + Double($0) * 7_200, latitude: 57.72, longitude: 10.58) }
        let folder = tempFolder()
        let darkroom = try Darkroom(folder: folder, library: FakeLibrary(days + trip), eyes: FakeEyes(), seed: 1, now: { noon })
        let work = Task {
            await darkroom.work { step in
                if case .looked = step, await darkroom.progress.looked >= 350 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await work.value
        #expect(await darkroom.progress.looked < 400)
        let seen = try DarkroomStore(folder: folder).surveyed
        #expect(trip.allSatisfy { seen[$0.id] != nil })
    }

    @Test func theNextFindWaitsAndNewPhotosGoFirst() async throws {
        let clock = TestClock(noon), library = FakeLibrary(library())
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { clock.time })
        await darkroom.work()
        let first = try #require(await darkroom.upcoming())
        #expect(first.isOpen)
        try await darkroom.show(first.suggestion.id)
        try await darkroom.decide(first.suggestion.id, keep: [])
        await darkroom.work()
        let next = try #require(await darkroom.upcoming())
        #expect(!next.isOpen && next.opens > Int64(clock.time.timeIntervalSince1970))
        #expect(next.suggestion.id != first.suggestion.id)

        // Enough is waiting, but these were taken since last time.
        await library.take((1...3).map { LibraryPhoto(id: "new-\($0)", taken: noon + Double($0) * 3_600) })
        clock.time = noon + 2 * 86_400   // he may skip a day
        await darkroom.work()
        let later = try #require(await darkroom.upcoming())
        #expect(later.isOpen)
        #expect(later.suggestion.photos.first?.photo.contains("new-") == true)
        #expect(await darkroom.suggestions.count { $0.photos.contains { $0.photo.contains("new-") } } == 1, "one is enough")
    }

    @Test func aFullRollOfFilmBringsTheNextFindTheSameDay() async throws {
        let clock = TestClock(noon), library = FakeLibrary(library())
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { clock.time })
        await darkroom.work()
        let first = try #require(await darkroom.upcoming()).suggestion
        try await darkroom.show(first.id)
        try await darkroom.decide(first.id, keep: [])
        await library.take((1...24).map { LibraryPhoto(id: "shot-\($0)", taken: noon + Double($0) * 60, isScreenshot: $0 == 24) })
        clock.time = noon + 3_600
        await darkroom.work()
        #expect(await darkroom.upcoming()?.mood != .film, "a screenshot isn't on the roll")
        await library.take([LibraryPhoto(id: "last", taken: noon + 1_800)])
        await darkroom.work()
        let drying = try #require(await darkroom.upcoming())
        #expect(drying.mood == .film && !drying.isOpen)
        clock.time = noon + 4 * 3_600
        #expect(await darkroom.upcoming()?.isOpen == true)
    }

    @Test @MainActor func theFindOnTheFirstScreenStaysWhenOneWithNewerPhotosGetsReady() async throws {
        let clock = TestClock(noon), library = FakeLibrary(library())
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { clock.time })
        await darkroom.work()
        let answered = try #require(await darkroom.upcoming()).suggestion
        try await darkroom.show(answered.id)
        try await darkroom.decide(answered.id, keep: [])
        clock.time = noon + 2 * 86_400

        let model = DarkroomModel(darkroom: darkroom, requestNotifications: {}, access: { .authorized })
        await model.refresh()
        guard case .found(let first) = model.screen else { Issue.record("\(model.screen)"); return }
        await library.take([LibraryPhoto(id: "new", taken: noon + 86_400)])
        await darkroom.work()
        await model.refresh()
        let newer = try #require(await darkroom.upcoming()).suggestion
        #expect(newer.id != first.id)
        #expect(model.screen == .found(first))

        await model.leave()
        await model.start()
        #expect(model.screen == .found(newer))
    }

    @Test @MainActor func theScreenSaysThatTheNextFindIsDrying() async throws {
        let darkroom = try Darkroom(folder: tempFolder(), library: FakeLibrary(library()), eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let model = DarkroomModel(darkroom: darkroom, access: { .authorized })
        await model.refresh()
        guard case .found(let first) = model.screen else { Issue.record("\(model.screen)"); return }
        try await darkroom.show(first.id)
        try await darkroom.decide(first.id, keep: [])
        await model.refresh()
        #expect(model.screen == .drying)
        let coming = await darkroom.upcoming()
        #expect(coming != nil && model.line.first?.suggestion == coming?.suggestion)
        #expect(model.line.allSatisfy { $0.suggestion.id != first.id && $0.clarity < 1 })
        // What is taken back doesn't wait.
        await model.undo(first)
        repeat { try await Task.sleep(for: .seconds(0.3)) } while model.isWorking
        let back = try #require(model.suggestions.first { $0.id == first.id })
        #expect(back.state == .waiting && model.screen == .found(back))
    }

    @Test func onAMacThereIsOneNewSuggestionADay() async throws {
        let clock = TestClock(noon)
        let darkroom = try Darkroom(folder: tempFolder(), library: FakeLibrary(library()), eyes: FakeEyes(), pace: .mac, seed: 1, now: { clock.time })
        await darkroom.work()
        await darkroom.work()
        let first = try #require(await darkroom.suggestions.first)
        #expect(await darkroom.suggestions.count == 1)

        // An answer doesn't bring the next one.
        try await darkroom.show(first.id)
        try await darkroom.decide(first.id, keep: [])
        await darkroom.work()
        #expect(await darkroom.suggestions.count == 1)

        // Nobody looks for a week.
        for day in 1...7 {
            clock.time = noon + Double(day) * 86_400
            await darkroom.work()
            #expect(await darkroom.suggestions.count == 1 + min(day, 3))
        }
    }

    @Test func theLogSaysWhyHeStoppedAndWhatBecameOfTodaysFinds() async throws {
        let clock = TestClock(noon), library = FakeLibrary(library())
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), pace: .mac, seed: 1, now: { clock.time })
        let made = await darkroom.work()
        let first = try #require(await darkroom.suggestions.first), count = first.photos.count
        #expect(made.hasPrefix("has made what he may today; made today: "))
        #expect(made.hasSuffix(" \(first.kind.rawValue) waiting \(count)/\(count)"))
        #expect(first.photos.allSatisfy { !made.contains($0.photo) })

        try await darkroom.show(first.id)
        try await darkroom.decide(first.id, keep: [])
        #expect(await darkroom.work().hasSuffix(" \(first.kind.rawValue) rejected"))

        clock.time = noon + 86_400
        #expect(await darkroom.work().contains(" waiting "), "yesterday's no longer counts")
        let stopped = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await darkroom.work()
        }
        #expect(await stopped.value.hasPrefix("stopped; "))
    }

    @Test @MainActor func workWithTheAppOpenIsLoggedToo() async throws {
        let darkroom = try Darkroom(folder: tempFolder(), library: FakeLibrary(library()), eyes: FakeEyes(), seed: 1, now: { noon })
        let log = WakeLog(folder: tempFolder())
        let model = DarkroomModel(darkroom: darkroom, log: log, requestNotifications: {}, access: { .authorized })
        await model.start()
        let entry = try #require(log.entries.first)
        #expect(log.entries.count == 1 && entry.source == .open && entry.outcome == .finished)
        #expect(entry.work?.developed ?? 0 > 0)
        #expect(entry.detail?.contains("made today: ") == true)
        #expect(Summary(log.entries, now: .now).days == 0, "it is no background time")

        await model.leave()
        await model.start()
        #expect(log.entries.count == 1, "a visit with nothing new to tell is left out")
    }

    @Test @MainActor func whatWentWrongCanBeSentWithoutANameInIt() async throws {
        let library = FakeLibrary([LibraryPhoto(id: "0", taken: noon - 86_400)])
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        let log = WakeLog(folder: tempFolder())
        let model = DarkroomModel(darkroom: darkroom, log: log, requestNotifications: {}, access: { .authorized })
        await model.start()
        #expect(model.newestProblem == nil)
        let find = try #require(await darkroom.suggestions.first)
        await library.set(isFull: true)
        try await darkroom.show(find.id)
        try await darkroom.decide(find.id, keep: Set(find.photos.map(\.photo)))
        await model.leave()
        await model.start()
        let entry = try #require(model.newestProblem)
        #expect(entry.problem == "copies not saved: NSCocoaErrorDomain 640")
        #expect(entry.detail?.contains("copies not saved: NSCocoaErrorDomain 640") == true)
        let report = try #require(ErrorReport(entry))
        #expect(report.text == entry.problem && report.platform == Here.platform && !report.model.isEmpty)

        await library.set(isFull: false)
        await darkroom.work()
        #expect(await darkroom.roundProblem == nil)
        #expect(model.newestProblem?.id == entry.id, "it can still be sent")
    }

    @Test func onAMacANewPhotoGoesFirstTheNextDay() async throws {
        let clock = TestClock(noon), library = FakeLibrary(library())
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), pace: .mac, seed: 1, now: { clock.time })
        func work(day: Double) async -> Int {
            clock.time = noon + day * 86_400
            await darkroom.work()
            return await darkroom.suggestions.count { $0.state == .waiting }
        }
        func answerNext() async throws -> Suggestion {
            let next = try #require(await darkroom.upcoming())
            #expect(next.isOpen)
            try await darkroom.show(next.suggestion.id)
            try await darkroom.decide(next.suggestion.id, keep: [])
            return next.suggestion
        }
        #expect(await work(day: 0) == 1)
        _ = try await answerNext()
        await library.take([LibraryPhoto(id: "new-1", taken: noon + 3_600)])
        #expect(await work(day: 0.2) == 0, "one a day, also when there is a new photo")
        #expect(await work(day: 1) == 1)
        #expect(await work(day: 2) == 2)
        #expect(await work(day: 3) == 3)
        #expect(await work(day: 4) == 3)
        #expect(try await answerNext().photos.map(\.photo) == ["cloud:new-1"])

        // Three are waiting already, and one more is enough.
        #expect(await work(day: 5) == 3)
        await library.take([LibraryPhoto(id: "new-2", taken: noon + 5.5 * 86_400)])
        #expect(await work(day: 6) == 4)
        #expect(await work(day: 7) == 4)
        #expect(try await answerNext().photos.map(\.photo) == ["cloud:new-2"])
    }

    @Test func onAMacTheLibraryIsLookedThroughInTurns() async throws {
        let clock = TestClock(noon)
        // Looking at each photo takes a quarter of a minute.
        let eyes = SlowEyes(clock: clock, seconds: 15)
        let darkroom = try Darkroom(folder: tempFolder(), library: FakeLibrary(library()), eyes: eyes, pace: .mac, seed: 1, now: { clock.time })
        await darkroom.work()
        #expect(await darkroom.progress == .init(looked: 20, photos: 26))
        await darkroom.work()
        #expect(await darkroom.progress.looked == 20, "too soon")
        clock.time = noon + 30 * 60
        await darkroom.work()
        #expect(await darkroom.progress.looked == 26)
        #expect(await darkroom.suggestions.count == 1)
    }

    @Test func onAMacASeriesIsLookedCloserAtInTurns() async throws {
        var sawASeries = false
        // Not every seed picks the trip first.
        for seed in 1...8 as ClosedRange<UInt64> {
            let clock = TestClock(noon)
            // A minute for each photo, and there are ten in a step.
            let eyes = SlowEyes(clock: clock, closer: 60)
            let darkroom = try Darkroom(folder: tempFolder(), library: FakeLibrary(library()), eyes: eyes, pace: .mac, seed: seed, now: { clock.time })
            await darkroom.work()
            guard clock.time > noon else { continue }
            sawASeries = true
            #expect(clock.time == noon + 10 * 60)
            #expect(await darkroom.suggestions.isEmpty)
            await darkroom.work()
            #expect(clock.time == noon + 10 * 60, "too soon")
            for turn in 1...2 {
                clock.time = noon + Double(turn) * 3_600
                await darkroom.work()
            }
            #expect(await darkroom.suggestions.map(\.kind) == [.trip])
        }
        #expect(sawASeries)
    }

    @Test func onlyWhatIsOfUseOnAnotherPhoneIsBackedUp() async throws {
        let folder = tempFolder()
        let darkroom = try Darkroom(folder: folder, library: FakeLibrary(library()), eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isExcludedFromBackupKey])
        let backedUp = try files.filter { try !isLeftOutOfBackup($0) }
        #expect(Set(files.map(\.lastPathComponent)) == ["notes.json", "previews", "shared", "suggestions", "survey.jsonl"])
        #expect(Set(backedUp.map(\.lastPathComponent)) == ["notes.json", "suggestions"])
    }

    @Test func carriesOnFromTheFilesAfterAStop() async throws {
        let folder = tempFolder(), library = FakeLibrary(library())
        let first = try Darkroom(folder: folder, library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        let work = Task { await first.work { step in if step == .developed { withUnsafeCurrentTask { $0?.cancel() } } } }
        await work.value
        #expect(await first.suggestions.count == 1)

        let second = try Darkroom(folder: folder, library: library, eyes: FakeEyes(), seed: 2, now: { noon })
        #expect(await second.suggestions == first.suggestions)
        await second.work()
        #expect(await second.suggestions.count == Proposals.maxWaiting)
    }

    @Test func aLongRunTakesOverFromAShortOne() async throws {
        let darkroom = try Darkroom(folder: tempFolder(), library: FakeLibrary(library()), eyes: FakeEyes(), seed: 1, now: { noon })
        let short = Task { await darkroom.work { _ in withUnsafeCurrentTask { $0?.cancel() } } }
        let long = Task { await darkroom.work() }
        _ = await short.value
        _ = await long.value
        #expect(await darkroom.suggestions.count == Proposals.maxWaiting)
    }

    @Test func oneMoreRoundGivesOneNewSuggestionHoweverManyAreWaiting() async throws {
        let darkroom = try Darkroom(folder: tempFolder(), library: FakeLibrary(library()), eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let before = await Set(darkroom.suggestions.map(\.id))
        #expect(before.count == Proposals.maxWaiting)
        guard case .found(let id) = await darkroom.oneMoreRound() else { Issue.record("found nothing"); return }
        #expect(await Set(darkroom.suggestions.map(\.id)) == before.union([id]))
        #expect(!before.contains(id))
        #expect(await darkroom.suggestions.first { $0.id == id }?.isReady(now: Int64(noon.timeIntervalSince1970)) == true)
        await darkroom.work()
        #expect(await darkroom.suggestions.count == before.count + 1, "ordinary rounds keep their limit")
    }

    @Test func oneMoreRoundStopsAfterOneAndSaysWhenNothingIsLeft() async throws {
        let library = FakeLibrary([LibraryPhoto(id: "a", taken: noon - 100 * 86_400)])
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        guard case .found = await darkroom.oneMoreRound() else { Issue.record("found nothing"); return }
        #expect(await darkroom.oneMoreRound() == .nothing)
        #expect(await darkroom.suggestions.count == 1)

        let many = try Darkroom(folder: tempFolder(), library: FakeLibrary(LateDeveloperTests.library()), eyes: FakeEyes(), seed: 1, now: { noon })
        _ = await many.oneMoreRound()
        #expect(await many.suggestions.count == 1)
    }

    @Test func oneMoreRoundSaysWhenThePhotoCannotBeFetched() async throws {
        let library = FakeLibrary([LibraryPhoto(id: "a", taken: noon - 100 * 86_400)])
        let folder = tempFolder()
        var store = try DarkroomStore(folder: folder)
        try store.add([Surveyed(id: "a", score: 0.5, look: 0, isDocument: false)])   // seen before it was only in iCloud
        await library.set(unreadable: ["a"])
        let darkroom = try Darkroom(folder: folder, library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        #expect(await darkroom.oneMoreRound() == .notReady)
        await library.set(unreadable: [])
        await darkroom.work()
        #expect(await darkroom.suggestions.first?.isReady(now: Int64(noon.timeIntervalSince1970)) == true)
    }

    @Test func oneMoreRoundFitsIntoAnOrdinaryOne() async throws {
        let darkroom = try Darkroom(folder: tempFolder(), library: FakeLibrary(library()), eyes: FakeEyes(), seed: 1, now: { noon })
        async let ordinary = darkroom.work()
        async let asked = darkroom.oneMoreRound()
        let round = await asked
        _ = await ordinary
        guard case .found(let id) = round else { Issue.record("\(round)"); return }
        #expect(await darkroom.suggestions.contains { $0.id == id })
        #expect(await darkroom.suggestions.count >= Proposals.maxWaiting)
    }

    @Test @MainActor func theScreenFollowsOneMoreRound() async throws {
        let library = FakeLibrary([LibraryPhoto(id: "a", taken: noon - 100 * 86_400)])
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1)
        let model = DarkroomModel(darkroom: darkroom, access: { .authorized })
        let asked = Task { await model.oneMoreRound() }
        while model.round == nil { await Task.yield() }
        #expect(model.screen == .working)
        await asked.value
        guard case .found(let suggestion) = model.screen else { Issue.record("\(model.screen)"); return }
        #expect(model.round == .found(suggestion.id))
        await model.oneMoreRound()
        #expect(model.round == .nothing)
        model.forgetRound()
        #expect(model.round == nil)

        let refused = DarkroomModel(darkroom: darkroom, access: { .denied })
        await refused.oneMoreRound()
        #expect(refused.round == nil)
    }

    @Test func savesACopyOfWhatIsKeptAndLearns() async throws {
        let library = FakeLibrary(library())
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        let keep = Set(trip.photos.prefix(2).map(\.photo))
        try await darkroom.show(trip.id)
        try await darkroom.decide(trip.id, keep: keep)
        await darkroom.work()

        #expect(await Set(library.saved.map { "cloud:\($0.id)" }) == keep)
        let copy = try Picture(file: try #require(await library.saved.first).copy)
        #expect(copy.width > 500, "the copy is made from the original, not the preview")
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .saved)

        await darkroom.work()
        #expect(await library.saved.count == 2, "never saved twice")
    }

    @Test func aPhotoKeptDuringATripIsInItsSeriesTooAndIsNotSavedTwice() async throws {
        let (library, trip, recipe) = try await tripWithAPhotoKeptBefore()
        #expect(trip.photos.first { $0.photo == "cloud:trip-2" }?.recipe == recipe)
        #expect(await Set(library.saved.map { "cloud:\($0.id)" }) == Set(trip.photos.map(\.photo)).subtracting(["cloud:trip-2"]))
    }

    @Test func aPhotoEditedBeforeItWasKeptIsNotSavedTwiceEither() async throws {
        let (library, trip, recipe) = try await tripWithAPhotoKeptBefore(edited: noon - 91 * 86_400)
        #expect(trip.photos.first { $0.photo == "cloud:trip-2" }?.recipe == recipe)
        #expect(await !library.saved.contains { $0.id == "trip-2" })
    }

    @Test func aPhotoEditedAfterItWasKeptIsDevelopedAndSavedAgain() async throws {
        let (library, trip, recipe) = try await tripWithAPhotoKeptBefore(edited: noon - 89 * 86_400)
        let again = try #require(trip.photos.first { $0.photo == "cloud:trip-2" })
        #expect(again.recipe != nil && again.recipe != recipe)
        #expect(await Set(library.saved.map { "cloud:\($0.id)" }) == Set(trip.photos.map(\.photo)))
    }

    /// The user kept one of the trip's photos, 90 days ago when it was shown on its own, and now keeps the whole trip.
    private func tripWithAPhotoKeptBefore(edited: Date? = nil) async throws -> (FakeLibrary, Suggestion, Recipe) {
        let library = FakeLibrary(library()), folder = tempFolder()
        if let edited { await library.edit("trip-2", at: edited) }
        var store = try DarkroomStore(folder: folder)
        let time = Int64(noon.timeIntervalSince1970) - 90 * 86_400, photo = "cloud:trip-2"
        let recipe = Recipe(balance: .none, style: .none, crop: Crop(x: 0, y: 0, width: 0.9, height: 0.9, angle: 0))
        let alone = try #require(
            Suggestion(id: "alone", kind: .single, photos: [photo], now: time, device: store.device)
                .developed(photo, recipe: recipe, now: time)?.shown(now: time)?.decided(keep: [photo], now: time)?.saved(now: time)
        )
        try store.save(alone)
        let darkroom = try Darkroom(folder: folder, library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        try await darkroom.show(trip.id)
        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.work()
        let saved = try #require(await darkroom.suggestions.first { $0.id == trip.id })
        #expect(saved.state == .saved)
        return (library, saved, recipe)
    }

    @Test func looksAgainAtAPhotoThatLeansOnceItIsLevel() async throws {
        func angle(_ eyes: LeaningEyes) async throws -> Double {
            let photos = [LibraryPhoto(id: "one", taken: noon - 100 * 86_400)]
            let darkroom = try Darkroom(folder: tempFolder(), library: FakeLibrary(photos), eyes: eyes, seed: 1, now: { noon })
            await darkroom.work()
            let recipe = try #require(await darkroom.suggestions.first?.photos.first?.recipe)
            return recipe.crop?.angle ?? 0
        }
        #expect(try await angle(LeaningEyes(again: Box(x: 0.1, y: 0.15, width: 0.8, height: 0.7))) == -4)
        // The box from the photo that leans is too large to be kept whole, so then the photo isn't turned.
        #expect(try await angle(LeaningEyes(again: nil)) == 0)
        #expect(try await angle(LeaningEyes(again: Box(x: 0.4, y: 0.4, width: 0.2, height: 0.2))) == 0, "only a part of it")
    }

    @Test func upCloseIsTheSamePartOfThePhoto() async throws {
        let library = FakeLibrary([LibraryPhoto(id: "a", taken: noon - 100 * 86_400)])
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(horizon: 4), seed: 1, now: { noon })
        await darkroom.work()
        let made = try #require(await darkroom.suggestions.first)
        let photo = try #require(made.photos.first)
        #expect(photo.recipe?.crop != nil)
        let cropped = try Picture(file: Data(contentsOf: await darkroom.preview(of: photo.photo, in: made))).width
        #expect(cropped < 400)
        let closeUp = try await darkroom.closeUp(of: photo.photo, in: made.id)
        #expect(closeUp.width == cropped, "the same part of the photo up close")
    }

    @Test func aShakenPhotoGivesWayToASharperMoment() async throws {
        let shaken = blocks(smear: 24), sharp = blocks(smear: 1)
        #expect(Shaken.chance(in: shaken) > 0.5 && Shaken.chance(in: sharp) < 0.1)
        let live = LibraryPhoto(id: "a", taken: noon - 100 * 86_400, hasVideo: true)
        let library = FakeLibrary([live], picture: shaken, video: [(1, shaken), (1.25, sharp), (2.5, sharp)])
        let folder = tempFolder(), chosen = Choice()
        let darkroom = try Darkroom(
            folder: folder, library: library, eyes: FakeEyes(), seed: 1, now: { noon }, freedom: { chosen.freedom.withLock { $0 } }
        )
        await darkroom.work()
        let first = try #require(await darkroom.suggestions.first), photo = try #require(first.photos.first?.photo)
        #expect(first.photos.first?.recipe != nil && first.photos.first?.recipe?.moment == nil)
        try await darkroom.show(first.id)
        try await darkroom.decide(first.id, keep: [])

        // Going further, the same photo may come back, because it looks different now.
        chosen.freedom.withLock { $0 = .steady }
        await darkroom.work()
        let second = try #require(await darkroom.suggestions.first { $0.id != first.id })
        #expect(second.photos.first?.recipe?.moment == 1.25)
        #expect(second.freedom == "steady")
        try await darkroom.show(second.id)
        try await darkroom.decide(second.id, keep: [photo])
        await darkroom.work()
        let copy = try Picture(file: try #require(await library.saved.first).copy)
        #expect(copy.width <= 512 && Shaken.chance(in: copy) < 0.1, "saved from the video")

        let looks = await library.looks
        await darkroom.work()
        #expect(await library.looks == looks, "searched only once")
        #expect(await darkroom.suggestions.count == 2)
    }

    @MainActor @Test func aChoiceIsRememberedAndBringsAPhotoBack() async throws {
        let suite = "test-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let live = LibraryPhoto(id: "a", taken: noon - 100 * 86_400, hasVideo: true)
        let library = FakeLibrary([live], picture: blocks(smear: 24), video: [(1, blocks(smear: 24)), (1.25, blocks(smear: 1))])
        let darkroom = try Darkroom(
            folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon },
            freedom: { UserDefaults(suiteName: suite).map { .chosen(in: $0) } ?? .classic }
        )
        let model = DarkroomModel(darkroom: darkroom, defaults: defaults, access: { .authorized })
        #expect(model.freedom == .classic)
        await darkroom.work()
        let first = try #require(await darkroom.suggestions.first)
        try await darkroom.show(first.id)
        try await darkroom.decide(first.id, keep: [])

        model.choose(.wild)
        #expect(model.freedom == .classic, "it isn't ready")
        model.choose(.steady)
        #expect(DarkroomModel(darkroom: nil, defaults: defaults).freedom == .steady)
        for _ in 0..<200 where !model.suggestions.contains(where: { $0.freedom == "steady" && $0.photos.first?.recipe != nil }) {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(model.suggestions.first { $0.id != first.id }?.photos.first?.recipe?.moment == 1.25)
    }

    @Test func theBackgroundIsBlurredByTheDepthOfTheMoment() async throws {
        let shaken = blocks(smear: 24)
        var untidy = blocks(smear: 1)
        untidy.rgba = untidy.rgba.enumerated().map { i, value in
            let x = i / 4 % untidy.width, y = i / 4 / untidy.width
            return i % 4 == 3 ? 255 : UInt8(min(max(Int(value) + ((x / 6 + y / 6) % 2 == 0 ? 20 : -20), 0), 255))
        }
        let live = LibraryPhoto(id: "a", taken: noon - 100 * 86_400, hasVideo: true)
        let library = FakeLibrary([live], picture: shaken, video: [(1.25, untidy)])
        let darkroom = try Darkroom(
            folder: tempFolder(), library: library, eyes: PetEyes(needsSharp: true), seed: 1, now: { noon }, freedom: { .steady }
        )
        await darkroom.work()
        let made = try #require(await darkroom.suggestions.first), photo = try #require(made.photos.first)
        #expect(photo.recipe?.moment == 1.25 && photo.recipe?.touch?.kind == .bokeh)
        try await darkroom.show(made.id)
        try await darkroom.decide(made.id, keep: [photo.photo])
        await darkroom.work()
        #expect(await library.saved.count == 1)
    }

    @Test func aVideoInTheCloudIsOnlyFetchedWhenThatIsFree() async throws {
        for isFree in [false, true] {
            let live = LibraryPhoto(id: "a", taken: noon - 100 * 86_400, hasVideo: true)
            let library = FakeLibrary([live], picture: blocks(smear: 24), video: [(1.25, blocks(smear: 1))])
            await library.set(inCloud: ["a"])
            let darkroom = try Darkroom(
                folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon }, mayDownload: { isFree }, freedom: { .steady }
            )
            await darkroom.work()
            #expect(await library.downloads == (isFree ? 2 : 0), "to search it, and to develop")
            #expect(await darkroom.suggestions.first?.photos.first?.recipe?.moment == (isFree ? 1.25 : nil))
        }
    }

    @Test func aSharpPhotoStays() async throws {
        let live = LibraryPhoto(id: "a", taken: noon - 100 * 86_400, hasVideo: true)
        let library = FakeLibrary([live], picture: blocks(smear: 1), video: [(1.5, blocks(smear: 1))])
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon }, freedom: { .steady })
        await darkroom.work()
        let recipe = try #require(await darkroom.suggestions.first?.photos.first?.recipe)
        #expect(recipe.moment == nil)
    }

    @Test func aCopyThatFailsIsTriedAgain() async throws {
        let library = FakeLibrary(library())
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        await library.set(unreadable: [String(trip.photos[0].photo.dropFirst(6))])
        try await darkroom.show(trip.id)
        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.work()
        #expect(await library.saved.count == trip.photos.count - 1)
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .kept)

        await library.set(unreadable: [])
        await darkroom.work()
        #expect(await library.saved.count == trip.photos.count)
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .saved)
    }

    private func shownTrip() async throws -> (Darkroom, FakeLibrary, Suggestion) {
        let library = FakeLibrary(library())
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        try await darkroom.show(trip.id)
        return (darkroom, library, trip)
    }

    @Test func aKeptPhotoIsSavedBeforeTheRestHasAnAnswer() async throws {
        let (darkroom, library, trip) = try await shownTrip()
        let first = trip.photos[0].photo
        _ = try await darkroom.keep(trip.id, [first])
        #expect(await darkroom.copies(of: trip.id).saved.isEmpty)
        await darkroom.work()
        #expect(await library.saved.count == 1)
        #expect(await darkroom.copies(of: trip.id).saved == [first])
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .shown)

        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.work()
        #expect(await library.saved.count == trip.photos.count, "the first isn't saved twice")
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .saved)
    }

    @Test func aChangeOfMindTakesTheCopyAway() async throws {
        let (darkroom, library, trip) = try await shownTrip()
        let first = trip.photos[0].photo
        _ = try await darkroom.keep(trip.id, [first])
        await darkroom.work()
        #expect(try await darkroom.keep(trip.id, []).isEmpty)
        #expect(await library.removed == ["copy:\(first.dropFirst(6))"])
        #expect(await darkroom.copies(of: trip.id).saved.isEmpty)

        _ = try await darkroom.keep(trip.id, [first])
        await darkroom.work()
        #expect(await library.saved.count == 2, "and it can be kept again")
        #expect(await darkroom.copies(of: trip.id).saved == [first])
    }

    @Test func aCopyTheUserWontDeleteStaysKept() async throws {
        let (darkroom, library, trip) = try await shownTrip()
        let first = trip.photos[0].photo
        _ = try await darkroom.keep(trip.id, [first])
        await darkroom.work()
        await library.refuseToRemove()
        #expect(try await darkroom.keep(trip.id, []) == [first])
        #expect(await darkroom.copies(of: trip.id).saved == [first])
    }

    /// A trip on screen, for someone who wants the originals edited.
    private func shownTripToEdit(in folder: URL? = nil) async throws -> (Darkroom, FakeLibrary, Suggestion, [String]) {
        let library = FakeLibrary(library())
        let darkroom = try Darkroom(folder: folder ?? tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon }, saving: { .edit })
        await darkroom.work()
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        try await darkroom.show(trip.id)
        return (darkroom, library, trip, trip.photos.map { String($0.photo.dropFirst(6)) })
    }

    @Test func theOriginalsOfASeriesAreEditedTogether() async throws {
        let (darkroom, library, trip, ids) = try await shownTripToEdit()
        _ = try await darkroom.keep(trip.id, [trip.photos[0].photo])
        await darkroom.photosMayAsk { true }
        await darkroom.work()
        #expect(await library.asked.isEmpty, "Photos would ask about each one")

        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.work()
        #expect(await library.asked == [Set(ids)])
        #expect(await library.saved.isEmpty, "no copies")
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .saved)
        let edited = try #require(await library.originals[ids[0]])
        #expect(try Picture(file: edited).width > 500, "made from the original, not the preview")
        await darkroom.work()
        #expect(await library.asked.count == 1, "never edited twice")
    }

    @Test func noOriginalIsEditedWhileNobodyIsThereToAnswer() async throws {
        let (darkroom, library, trip, ids) = try await shownTripToEdit()
        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.photosMayAsk { false }
        await darkroom.work()
        #expect(await library.asked.isEmpty)
        #expect(await library.saved.isEmpty)
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .kept)
        await darkroom.photosMayAsk { true }
        await darkroom.work()
        #expect(await library.asked == [Set(ids)])
    }

    @Test func aNoToTheEditGivesCopies() async throws {
        let (darkroom, library, trip, ids) = try await shownTripToEdit()
        await library.refuseEdits()
        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.photosMayAsk { true }
        await darkroom.work()
        #expect(await library.asked.count == 1, "asked once and not again")
        #expect(await Set(library.saved.map(\.id)) == Set(ids))
        #expect(await library.originals.isEmpty)
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .saved)
        #expect(await Set(darkroom.copiedInstead(of: trip.id).values) == [.notAllowed], "and it says why")
    }

    @Test func aPhotoThatCantBeChangedGetsACopy() async throws {
        let (darkroom, library, trip, ids) = try await shownTripToEdit()
        await library.set(cannotEdit: [ids[1]])
        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.photosMayAsk { true }
        await darkroom.work()
        #expect(await library.asked == [Set(ids).subtracting([ids[1]])])
        #expect(await library.saved.map(\.id) == [ids[1]])
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .saved)
        #expect(await darkroom.copiedInstead(of: trip.id) == [trip.photos[1].photo: .cannotEdit], "and it says why")
        #expect(await darkroom.mayEdit(trip.photos[1].photo) == .no, "also before the answer")
        #expect(await darkroom.mayEdit(trip.photos[0].photo) == .yes)
    }

    @Test func theUsersOwnEditOnlyGoesAfterAWarning() async throws {
        let (darkroom, library, trip, ids) = try await shownTripToEdit()
        await library.set(usersEdits: [ids[0], ids[1]])
        #expect(await darkroom.mayEdit(trip.photos[0].photo) == .overUsersEdit)
        try await darkroom.markWarned([trip.photos[0].photo], in: trip.id)
        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.photosMayAsk { true }
        await darkroom.work()
        #expect(await library.asked == [Set(ids).subtracting([ids[1]])])
        #expect(await library.saved.map(\.id) == [ids[1]])
        #expect(await darkroom.copiedInstead(of: trip.id) == [trip.photos[1].photo: .notWarned])
    }

    /// What Photos knows about an edit may be in iCloud.
    @Test func aPhotoItCantTellAboutYetWaitsInsteadOfGettingACopy() async throws {
        let (darkroom, library, trip, ids) = try await shownTripToEdit()
        await library.set(cannotTell: [ids[1]])
        #expect(await darkroom.mayEdit(trip.photos[1].photo) == nil)
        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.photosMayAsk { true }
        await darkroom.work()
        #expect(await library.saved.isEmpty)
        #expect(await darkroom.copies(of: trip.id).failed == [trip.photos[1].photo])
        await library.set(cannotTell: [])
        await darkroom.work()
        #expect(await library.asked == [Set(ids).subtracting([ids[1]]), [ids[1]]])
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .saved)
    }

    @Test func heTellsHowFarHeIsWithTheOriginals() async throws {
        let (darkroom, _, trip, ids) = try await shownTripToEdit()
        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.photosMayAsk { true }
        let told = Mutex<[Editing?]>([])
        await darkroom.tellAboutEdits { id, stage in
            #expect(id == trip.id)
            told.withLock { $0.append(stage) }
        }
        await darkroom.work()
        let numbers = 1...ids.count
        let expected: [Editing?] = numbers.map { .developing($0, of: ids.count) } + numbers.map { .preparing($0, of: ids.count) } + [.asking, nil]
        #expect(told.withLock { $0 } == expected)
    }

    @Test func whatCantBeMadeReadyIsTriedAgainOrSavedAsCopies() async throws {
        let (darkroom, library, trip, ids) = try await shownTripToEdit()
        await library.set(notReady: Set(ids))
        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.photosMayAsk { true }
        let account = await darkroom.work()
        #expect(account.contains("not edited: notLive"))
        #expect(await darkroom.editAccount == "notLive")
        #expect(await library.asked.isEmpty)
        #expect(await library.saved.isEmpty)
        #expect(await darkroom.copies(of: trip.id).failed == Set(trip.photos.map(\.photo)), "the screen can say so")
        await library.set(notReady: [])
        await darkroom.work()
        #expect(await library.asked.isEmpty, "a new round begins at every visit, and doesn't start over by itself")
        #expect(await darkroom.copies(of: trip.id).failed == Set(trip.photos.map(\.photo)))

        await library.set(notReady: [ids[0]])
        await darkroom.retry(trip.id)
        #expect(await darkroom.copies(of: trip.id).failed.isEmpty)
        await darkroom.work()
        #expect(await library.asked == [Set(ids.dropFirst())])
        #expect(await darkroom.editsSeen == "\(ids.count - 1)/\(ids.count)")
        #expect(await darkroom.copies(of: trip.id).failed == [trip.photos[0].photo])

        await darkroom.giveCopies(of: trip.id)
        await darkroom.work()
        #expect(await library.saved.map(\.id) == [ids[0]])
        #expect(await library.asked.count == 1)
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .saved)
    }

    @Test func whoeverIsTiredOfWaitingForPhotosGetsCopies() async throws {
        let (darkroom, library, trip, ids) = try await shownTripToEdit()
        await library.neverAnswer()
        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.photosMayAsk { true }
        let work = Task { await darkroom.work() }
        for _ in 0..<600 where await library.asked.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        await darkroom.giveCopies(of: trip.id)
        _ = await work.value
        #expect(await library.asked == [Set(ids)])
        #expect(await Set(library.saved.map(\.id)) == Set(ids))
        #expect(await library.originals.isEmpty)
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .saved)
    }

    /// The app is stopped between the yes in Photos and the note of it, which the copy of its folder stands for.
    @Test func aYesIsNotForgottenIfTheAppIsStoppedRightAfter() async throws {
        let folder = tempFolder(), later = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let (darkroom, library, trip, ids) = try await shownTripToEdit(in: folder)
        await library.set(afterYes: { try? FileManager.default.copyItem(at: folder, to: later) })
        try await darkroom.decide(trip.id, keep: Set(trip.photos.map(\.photo)))
        await darkroom.photosMayAsk { true }
        await darkroom.work()

        let again = try Darkroom(folder: later, library: library, eyes: FakeEyes(), seed: 1, now: { noon }, saving: { .edit })
        #expect(await again.suggestions.first { $0.id == trip.id }?.state == .kept)
        await again.photosMayAsk { true }
        await again.work()
        #expect(await library.asked == [Set(ids)], "not edited again")
        #expect(await library.saved.isEmpty)
        #expect(await again.suggestions.first { $0.id == trip.id }?.state == .saved)
    }

    @Test func whatIsKeptHalfwayIsEditedOnTheWayOutAndCanBeUndone() async throws {
        let (darkroom, library, trip, ids) = try await shownTripToEdit()
        let first = trip.photos[0].photo
        _ = try await darkroom.keep(trip.id, [first])
        await darkroom.close()
        await darkroom.photosMayAsk { true }
        await darkroom.work()
        #expect(await library.asked == [[ids[0]]])
        #expect(await darkroom.copies(of: trip.id).saved == [first])
        #expect(await darkroom.suggestions.first { $0.id == trip.id }?.state == .shown)

        try await darkroom.show(trip.id)
        #expect(try await darkroom.keep(trip.id, []).isEmpty)
        #expect(await library.originals.isEmpty, "the original is back")
        #expect(await library.removed.isEmpty, "and nothing is deleted")
        #expect(await darkroom.copies(of: trip.id).saved.isEmpty)
    }

    @Test func aKeptPhotoThatCantBeSavedSaysSo() async throws {
        let (darkroom, library, trip) = try await shownTrip()
        let first = trip.photos[0].photo
        await library.set(unreadable: [String(first.dropFirst(6))])
        _ = try await darkroom.keep(trip.id, [first])
        await darkroom.work()
        #expect(await darkroom.copies(of: trip.id).failed == [first])
    }

    @Test func aBlurredBackgroundIsInThePreviewAndTheCopy() async throws {
        let library = FakeLibrary(library(), isUntidy: true)
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: PetEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        let touched = trip.photos.filter { $0.recipe?.touch != nil }
        #expect(touched.count == 1, "one extra in a series is plenty")
        let photo = try #require(touched.first)
        #expect(photo.recipe?.touch?.kind == .bokeh)
        try await darkroom.show(trip.id)
        let preview = try Picture(file: Data(contentsOf: await darkroom.preview(of: photo.photo, in: trip)))
        try await darkroom.decide(trip.id, keep: [photo.photo])
        await darkroom.work()

        /// How much neighbours differ along a line across the photo.
        func unrest(_ picture: Picture, _ columns: Range<Double>, row: Double) -> Int {
            let start = Int(row * Double(picture.height)) * picture.width
            return (Int(columns.lowerBound * Double(picture.width))..<Int(columns.upperBound * Double(picture.width)))
                .reduce(0) { $0 + abs(Int(picture.rgba[(start + $1) * 4]) - Int(picture.rgba[(start + $1 + 1) * 4])) }
        }
        let copy = try Picture(file: try #require(await library.saved.first).copy)
        for picture in [preview, copy] {
            let pet = unrest(picture, 0.4..<0.6, row: 0.6), garden = unrest(picture, 0.4..<0.6, row: 0.1)
            #expect(garden * 3 < pet, "\(garden) and \(pet)")
        }
    }

    @Test func onMobileDataNothingIsFetchedUntilTheUserAsks() async throws {
        let library = FakeLibrary(library()), connection = FakeConnection()
        let all = await library.all.map(\.id)
        await library.set(inCloud: Set(all))
        let darkroom = try Darkroom(
            folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon }, mayDownload: { await connection.isFree }
        )
        await darkroom.work()
        #expect(await library.downloads == 0)
        #expect(await darkroom.suggestions.allSatisfy { $0.photos.allSatisfy { $0.recipe == nil } })

        await connection.set(isFree: true)
        await darkroom.work()
        let single = try #require(await darkroom.suggestions.first { $0.kind == .single })
        #expect(single.isReady(now: Int64(noon.timeIntervalSince1970)))

        await connection.set(isFree: false)
        let before = await library.downloads
        #expect(try await darkroom.before(single.photos[0].photo).width == 400, "the user is looking at it")
        #expect(await library.downloads == before + 1)
        try await darkroom.show(single.id)
        try await darkroom.decide(single.id, keep: Set(single.photos.map(\.photo)))
        await darkroom.work()
        #expect(await library.saved.isEmpty)
        #expect(await darkroom.suggestions.first { $0.id == single.id }?.state == .kept, "it waits")

        await connection.set(isFree: true)
        await darkroom.work()
        #expect(await library.saved.count == 1)
    }

    @Test func aTripThatIsMostlyInICloudWaitsAndIsThenOfferedWhole() async throws {
        let library = FakeLibrary(library()), connection = FakeConnection()
        let trip = Set((1..<6).map { "trip-\($0)" })
        await library.set(onlyInCloud: trip.union(["home-3"]))
        let folder = tempFolder()
        let darkroom = try Darkroom(
            folder: folder, library: library, eyes: FakeEyes(), seed: 1, now: { noon }, mayDownload: { await connection.isFree }
        )
        await darkroom.work()
        #expect(await library.downloads == 0)
        #expect(await darkroom.progress.looked == 20)
        #expect(await darkroom.suggestions.contains { $0.kind == .single }, "the rest doesn't wait")
        #expect(await !darkroom.suggestions.contains { $0.kind == .trip })

        // Room for the trip.
        for suggestion in await darkroom.suggestions {
            try await darkroom.show(suggestion.id)
            try await darkroom.decide(suggestion.id, keep: [])
        }
        await connection.set(isFree: true)
        await darkroom.work()
        #expect(await darkroom.suggestions.first { $0.kind == .trip }?.photos.count == 6)
        #expect(await library.fetched == trip, "only what the trip needs")
        #expect(await darkroom.progress.looked == 25)
    }

    @Test func aTripThatCannotBeFetchedDoesNotStopTheRest() async throws {
        let library = FakeLibrary(library())
        await library.set(onlyInCloud: ["trip-1", "trip-2"])
        await library.set(unreadable: ["trip-1"])
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        #expect(await !darkroom.suggestions.contains { $0.kind == .trip })
        #expect(await darkroom.suggestions.contains { $0.kind == .single })
    }

    @Test func whatHeCantLookAtIsLeftAloneForADay() async throws {
        let library = FakeLibrary(library()), clock = TestClock(noon)
        await library.set(onlyInCloud: ["home-3"])
        await library.set(unreadable: ["home-4"])
        let darkroom = try Darkroom(
            folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { clock.time }, mayDownload: { false }
        )
        func tries() async -> [Int] {
            let all = await library.tries
            return ["home-3", "home-4"].map { id in all.count { $0 == id } }
        }
        let account = await darkroom.work()
        #expect(await tries() == [1, 1])
        #expect(account.contains("1 can't be looked at; 1 only in iCloud"))
        clock.time = noon + 3_600
        await darkroom.work()
        #expect(await tries() == [1, 1])
        clock.time = noon + 25 * 3_600
        await library.set(onlyInCloud: [])
        await library.set(unreadable: [])
        await darkroom.work()
        #expect(await !tries().contains(1), "and then tried again")
    }

    /// To ask about thousands takes minutes, and iOS often quits the app between two rounds.
    @Test func heRemembersWhatIsOnlyInICloud() async throws {
        let library = FakeLibrary(library()), folder = tempFolder(), clock = TestClock(noon)
        await library.set(onlyInCloud: ["home-3", "home-4"])
        func darkroom() throws -> Darkroom {
            try Darkroom(folder: folder, library: library, eyes: FakeEyes(), seed: 1, now: { clock.time }, mayDownload: { false })
        }
        func tries() async -> Int { await library.tries.count { $0 == "home-3" || $0 == "home-4" } }
        let first = try darkroom()
        await first.work()
        let through = Darkroom.Progress(looked: 24, photos: 26)
        #expect(await first.progress == through)
        #expect(await tries() == 2)

        clock.time = noon + 3_600
        let second = try darkroom()
        await second.work()
        #expect(await second.progress == through)
        #expect(await tries() == 2, "also after the app was quit")

        clock.time = noon + 25 * 3_600
        await library.set(onlyInCloud: [])
        let third = try darkroom()
        await third.work()
        #expect(await third.progress == .init(looked: 26, photos: 26), "and a day later he asks again")
    }

    @Test func aFewPhotosAreFetchedFromICloudEveryDay() async throws {
        let all = (0..<20).map { LibraryPhoto(id: "photo-\($0)", taken: noon - Double(200 - $0) * 86_400) }
        let library = FakeLibrary(all), folder = tempFolder(), clock = TestClock(noon), connection = FakeConnection()
        let isOnPower = Mutex(false), cloud = Set((0..<12).map { "photo-\($0)" })
        await library.set(onlyInCloud: cloud)
        func darkroom() throws -> Darkroom {
            try Darkroom(
                folder: folder, library: library, eyes: FakeEyes(), pace: Pace(fetchedPerDay: 5), seed: 1, now: { clock.time },
                mayDownload: { await connection.isFree }, isOnPower: { isOnPower.withLock { $0 } }
            )
        }
        let first = try darkroom()
        await connection.set(isFree: true)
        await first.work()
        #expect(await library.fetched.isEmpty, "not on battery")
        isOnPower.withLock { $0 = true }
        await connection.set(isFree: false)
        await first.work()
        #expect(await library.fetched.isEmpty, "nor on mobile data")
        #expect(await first.isHeldUp)

        await connection.set(isFree: true)
        #expect(await first.work().contains("fetched 5 from iCloud"))
        #expect(await first.progress.looked == 13)
        #expect(await !first.isHeldUp, "the rest is for another day")
        let second = try darkroom()
        await second.work()
        #expect(await second.progress.looked == 13, "enough for one day, also after the app was quit")

        // Two that can't be fetched don't stand in the way of the others for good.
        let left = cloud.subtracting(await library.fetched), stuck = Set(left.sorted { fingerprint($0) < fingerprint($1) }.prefix(2))
        await library.set(onlyInCloud: left)
        await library.set(unreadable: stuck)
        for day in 1...2 {
            clock.time = noon + Double(day) * 86_400 + 60
            await second.work()
        }
        #expect(await second.progress.looked == 18)
    }

    @MainActor @Test func wiFiIsRequiredUntilTheUserSaysOtherwise() throws {
        let suite = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = DarkroomModel(darkroom: nil, defaults: defaults, access: { .authorized })
        #expect(model.onlyOnWiFi)
        model.require(wiFi: false)
        #expect(!model.onlyOnWiFi && !WiFi.isRequired(in: defaults))
        #expect(!DarkroomModel(darkroom: nil, defaults: defaults, access: { .authorized }).onlyOnWiFi)
        model.require(wiFi: true)
        #expect(WiFi.isRequired(in: defaults))
    }

    /// When the user lets him go further, he looks at the old Live Photos again. There can be thousands, and only new ones count as progress.
    @Test func newPhotosComeBeforeThoseHeLooksAtAgain() async throws {
        func live(_ name: String, daysAgo: Int) -> [LibraryPhoto] {
            (0..<20).map { LibraryPhoto(id: "\(name)-\($0)", taken: noon - Double(daysAgo + $0) * 86_400, hasVideo: true) }
        }
        let library = FakeLibrary(live("old", daysAgo: 100), picture: blocks(smear: 1)), chosen = Choice()
        let darkroom = try Darkroom(
            folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon }, freedom: { chosen.freedom.withLock { $0 } }
        )
        await darkroom.work()
        #expect(await darkroom.progress == .init(looked: 20, photos: 20))

        chosen.freedom.withLock { $0 = .steady }
        await library.take(live("new", daysAgo: 200))
        let before = await library.tries.count
        let account = await darkroom.work()
        let tries = await library.tries.dropFirst(before)
        #expect(tries.prefix(20).allSatisfy { $0.hasPrefix("new-") })
        #expect(tries.contains { $0.hasPrefix("old-") }, "and then those he has seen")
        #expect(await darkroom.progress == .init(looked: 40, photos: 40))
        #expect(!account.contains("to look at"))
    }

    @Test func aVideoThatCannotBeReadIsLeftAloneForADay() async throws {
        let clock = TestClock(noon), live = LibraryPhoto(id: "a", taken: noon - 100 * 86_400, hasVideo: true)
        let library = FakeLibrary([live], picture: blocks(smear: 24), video: [(1.25, blocks(smear: 1))])
        await library.set(inCloud: ["a"])
        let folder = tempFolder()
        func darkroom() throws -> Darkroom {
            try Darkroom(
                folder: folder, library: library, eyes: FakeEyes(), seed: 1, now: { clock.time }, mayDownload: { false }, freedom: { .steady }
            )
        }
        let first = try darkroom()
        let account = await first.work()
        #expect(await library.videoTries == 1)
        #expect(account.contains("1 videos can't be searched"))
        clock.time = noon + 3_600
        await first.work()
        #expect(await library.videoTries == 1)
        let second = try darkroom()
        await second.work()
        #expect(await library.videoTries == 1, "also after the app was quit")
        clock.time = noon + 25 * 3_600
        await second.work()
        #expect(await library.videoTries == 2, "and then tried again")
    }

    @Test func aDeletedPhotoIsNoLongerSuggested() async throws {
        let library = FakeLibrary(library())
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let single = try #require(await darkroom.suggestions.first { $0.kind == .single })
        await library.delete([String(single.photos[0].photo.dropFirst(6))])
        await darkroom.work()
        #expect(await !darkroom.suggestions.contains { $0.id == single.id })
    }
}

/// From an answer on screen to a stored decision. In the same suite, so that these also run one at a time.
@MainActor extension DarkroomTests {
    /// Opens the trip, which has several photos.
    private func openTrip() async throws -> (DarkroomModel, Darkroom, Suggestion) {
        let darkroom = try Darkroom(folder: tempFolder(), library: FakeLibrary(library()), eyes: FakeEyes(), seed: 1, now: { noon })
        await darkroom.work()
        let model = DarkroomModel(darkroom: darkroom, access: { .authorized })
        await model.refresh()
        let trip = try #require(model.suggestions.first { $0.kind == .trip })
        await model.open(trip)
        return (model, darkroom, trip)
    }

    /// A final answer starts work that nobody waits for. It must be over before the next test.
    private func rest(_ model: DarkroomModel) async throws {
        repeat { try await Task.sleep(for: .seconds(0.3)) } while model.isWorking
    }

    private func stored(_ trip: Suggestion, in darkroom: Darkroom) async throws -> Suggestion {
        try #require(await darkroom.suggestions.first { $0.id == trip.id })
    }

    @Test func keepingAllIsDecidedRightAway() async throws {
        let (model, darkroom, trip) = try await openTrip()
        await model.judge(keep: true)
        #expect(try await stored(trip, in: darkroom).state == .shown)
        await model.keepTheRest()
        #expect(model.isFinal)
        let decided = try await stored(trip, in: darkroom)
        #expect([.kept, .saved].contains(decided.state))
        #expect(decided.photos.allSatisfy { $0.kept == true })
        try await rest(model)
        #expect(try await stored(trip, in: darkroom).state == .saved)
    }

    @Test func aBinnedPhotoIsDecidedOnceWhenTheUserMovesOn() async throws {
        let (model, darkroom, trip) = try await openTrip()
        await model.judge(keep: false)
        await model.keepTheRest()
        #expect(!model.isFinal)
        #expect(try await stored(trip, in: darkroom).state == .shown, "it can still be put back")

        await model.settle()
        let decided = try await stored(trip, in: darkroom)
        #expect(decided.photos.map(\.kept) == [false] + Array(repeating: true, count: trip.photos.count - 1))
        try await rest(model)
        let saved = try await stored(trip, in: darkroom)
        await model.settle()
        await model.close()
        #expect(try await stored(trip, in: darkroom) == saved, "asking again changes nothing")
        try await rest(model)
    }

    @Test func closingWithoutAllAnswersDecidesNothing() async throws {
        let (model, darkroom, trip) = try await openTrip()
        await model.judge(keep: false)
        await model.close()
        let left = try await stored(trip, in: darkroom)
        #expect(left.state == .shown)
        #expect(left.photos.allSatisfy { $0.kept == nil })
    }

    @Test func whatWasKeptIsRememberedHalfway() async throws {
        let (model, darkroom, trip) = try await openTrip()
        await model.judge(keep: true)
        await model.close()
        try await rest(model)
        let left = try await stored(trip, in: darkroom)
        #expect(left.state == .shown)
        await model.open(left)
        #expect(model.verdicts.keep == [trip.photos[0].photo])
        #expect(model.verdicts.current == 1)
        #expect(model.savedCopies == [trip.photos[0].photo])
    }

    @Test func editingTheOriginalIsAChoiceThatIsRemembered() async throws {
        let suite = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = DarkroomModel(darkroom: nil, defaults: defaults, access: { .notDetermined })
        #expect(model.saving == .copy, "off until the user turns it on")
        model.choose(.edit)
        #expect(DarkroomModel(darkroom: nil, defaults: defaults, access: { .notDetermined }).saving == .edit)
    }

    @Test func whatIsNotSavedYetIsInSightAfterARestart() async throws {
        let suite = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: suite)), folder = tempFolder()
        defer { defaults.removePersistentDomain(forName: suite) }
        Saving.edit.choose(in: defaults)
        let library = FakeLibrary(library())
        let first = try Darkroom(folder: folder, library: library, eyes: FakeEyes(), seed: 1, now: { noon }, saving: { .edit })
        await first.work()
        let trip = try #require(await first.suggestions.first { $0.kind == .trip })
        try await first.show(trip.id)
        try await first.decide(trip.id, keep: Set(trip.photos.map(\.photo)))

        let second = try Darkroom(folder: folder, library: library, eyes: FakeEyes(), seed: 1, now: { noon }, saving: { .edit })
        await second.work()   // nobody is there to answer Photos
        let model = DarkroomModel(darkroom: second, defaults: defaults, access: { .authorized })
        await model.refresh()
        #expect(model.waiting?.photos == trip.photos.map(\.photo))
        await model.openWaiting()
        guard case .done(let shown) = model.screen else { Issue.record("\(model.screen)"); return }
        #expect(shown.id == trip.id && shown.state == .kept)

        await second.photosMayAsk { true }
        await second.work()
        await model.refresh()
        #expect(model.waiting == nil)
        #expect(await library.asked.count == 1)
        await model.close()
        try await rest(model)
    }

    @Test func whatWasBinnedCanBeTakenBack() async throws {
        let (model, darkroom, trip) = try await openTrip()
        for _ in trip.photos { await model.judge(keep: false) }
        await model.close()
        try await rest(model)
        let binned = try await stored(trip, in: darkroom)
        #expect(binned.state == .rejected)
        await model.undo(binned)
        #expect(try await stored(trip, in: darkroom).state == .waiting)
        try await rest(model)
    }
}

/// Photos that were shared to the app. In the same suite, so that these also run one at a time.
extension DarkroomTests {
    /// The picture the fake library gives for `id`, as a file that says when it was taken.
    private func file(of id: String, taken: String?) throws -> Data {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        var exif: [CFString: Any] = [:]
        if let taken { exif = [kCGImagePropertyExifDateTimeOriginal: taken, kCGImagePropertyExifOffsetTimeOriginal: "+00:00"] }
        CGImageDestinationAddImage(
            destination, try testPicture(seed: Int(fingerprint(id) % 50)).image(), [kCGImagePropertyExifDictionary: exif] as CFDictionary
        )
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func darkroom(_ library: FakeLibrary) throws -> Darkroom {
        try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon })
    }

    @Test(arguments: [(0, "Found one from today."), (1, "Found one from yesterday."), (2, "Found one from the day before yesterday."), (3, "Found one from this month.")])
    func aPhotoFromTheLibraryIsToldByItsDay(days: Int, title: String) async throws {
        let library = FakeLibrary([LibraryPhoto(id: "a", taken: noon - 1_800, latitude: nil, longitude: nil)])
        let darkroom = try Darkroom(folder: tempFolder(), library: library, eyes: FakeEyes(), seed: 1, now: { noon + Double(days) * 86_400 })
        let find = Suggestion(id: "find", kind: .single, photos: ["cloud:a"], now: Int64(noon.timeIntervalSince1970), device: "test")
        #expect(await darkroom.found(find).title == title)
        #expect(await darkroom.found(find, inNotification: true).title == "Found one from this month.")
    }

    @Test func readsWhenAPhotoWasTaken() throws {
        #expect(dateTaken(of: try file(of: "a", taken: "2026:12:26 12:00:00")) == noon)
        #expect(dateTaken(of: try file(of: "a", taken: nil)) == nil)
    }

    @Test func aPhotoFromElsewhereIsDevelopedAndSavedWithItsDate() async throws {
        let library = FakeLibrary([]), darkroom = try darkroom(library)
        let asked = try await darkroom.ask(for: file(of: "a", taken: "2026:07:14 12:00:00"))
        #expect(asked.kind == .asked)
        #expect(asked.isReady(now: Int64(noon.timeIntervalSince1970)))
        #expect(try await darkroom.before(asked.photos[0].photo).width == 400)
        #expect(await darkroom.found(asked).title == "This one was your idea.")

        try await darkroom.show(asked.id)
        try await darkroom.decide(asked.id, keep: [asked.photos[0].photo])
        await darkroom.work()
        #expect(await library.added.map(\.taken) == [Date(timeIntervalSince1970: 1_784_030_400)])
        #expect(await darkroom.suggestions.first?.state == .saved)

        await darkroom.work()
        await #expect(throws: PhotoLibraryError.self, "the private copy is gone") { try await darkroom.before(asked.photos[0].photo) }
    }

    @Test func theOriginalIsUsedWhenItIsInTheLibrary() async throws {
        let library = FakeLibrary([LibraryPhoto(id: "a", taken: noon), LibraryPhoto(id: "b", taken: noon - 60)])
        let darkroom = try darkroom(library)
        let asked = try await darkroom.ask(for: file(of: "a", taken: "2026:12:26 12:00:00"))
        #expect(asked.photos.map(\.photo) == ["cloud:a"])
        let again = try await darkroom.ask(for: file(of: "a", taken: "2026:12:26 12:00:00"))
        #expect(again.id == asked.id, "it is waiting already")
    }

    @Test func ifThereIsAnyDoubtItIsANewPhoto() async throws {
        // Two from the same second, which look alike.
        let library = FakeLibrary([LibraryPhoto(id: "a", taken: noon), LibraryPhoto(id: "a2", taken: noon)])
        let asked = try await darkroom(library).ask(for: file(of: "a", taken: "2026:12:26 12:00:00"))
        #expect(asked.photos[0].photo.hasPrefix("shared:"))
    }

    @Test func aPhotoSharedWhileTheWorkStartsIsNotTakenForDeleted() async throws {
        let library = FakeLibrary([]), darkroom = try darkroom(library)
        let photo = try file(of: "a", taken: nil)
        await library.set(duringLookup: { _ = try? await darkroom.ask(for: photo) })
        await darkroom.work()
        let asked = try #require(await darkroom.suggestions.first)
        #expect(asked.isReady(now: Int64(noon.timeIntervalSince1970)))
        #expect(try await darkroom.before(asked.photos[0].photo).width == 400)
    }

    @Test func whatIsNotAPhotoLeavesNothingBehind() async throws {
        let darkroom = try darkroom(FakeLibrary([]))
        await #expect(throws: PhotoLibraryError.self) { try await darkroom.ask(for: Data("not a photo".utf8)) }
        #expect(await darkroom.suggestions.isEmpty)
    }
}

private final class Clock: @unchecked Sendable {
    var now = noon
}

private actor Postbox {
    var isOpen = true
    private(set) var reports: [Report] = []

    func set(isOpen: Bool) { self.isOpen = isOpen }
    func take(_ report: Report) -> Bool {
        reports.append(report)
        return isOpen
    }
}

/// The anonymous statistics.
extension DarkroomTests {
    /// With `decided` answers already given, and one photo that is ready.
    private func prepared(decided: Int) throws -> URL {
        let folder = tempFolder()
        var store = try DarkroomStore(folder: folder)
        for number in 0..<decided { try store.save(#require(Suggestion.binned("old-\(number)", now: noon))) }
        let recipe = Recipe(balance: .none, style: StyleName.warm.style, crop: .whole)
        let seconds = Int64(noon.timeIntervalSince1970)
        try store.save(#require(Suggestion(id: "new", kind: .single, photos: ["a"], now: seconds, device: "test").developed("a", recipe: recipe, now: seconds)))
        return folder
    }

    @Test func asksAfterTenAnswersAndTakesNoForAnAnswer() async throws {
        let folder = try prepared(decided: Proposals.statisticsAskAfter - 1)
        let darkroom = try Darkroom(folder: folder, library: FakeLibrary([]), eyes: FakeEyes(), now: { noon })
        #expect(await !darkroom.shouldAskAboutStatistics)
        try await darkroom.show("new")
        try await darkroom.decide("new", keep: ["a"])
        #expect(await darkroom.shouldAskAboutStatistics)
        #expect(await darkroom.statistics == Statistics(), "nothing is counted before a yes")

        try await darkroom.allowStatistics(false)
        let restarted = try Darkroom(folder: folder, library: FakeLibrary([]), eyes: FakeEyes(), now: { noon })
        #expect(await !restarted.shouldAskAboutStatistics)
        #expect(await restarted.statistics.choice == false)
    }

    @Test func anAnswerIsCountedAlsoAfterARestart() async throws {
        let folder = try prepared(decided: 0)
        let first = try Darkroom(folder: folder, library: FakeLibrary([]), eyes: FakeEyes(), now: { noon })
        try await first.allowStatistics(true)
        try await first.show("new")

        let second = try Darkroom(folder: folder, library: FakeLibrary([]), eyes: FakeEyes(), now: { noon })
        try await second.decide("new", keep: [])
        let counted = try #require(await second.statistics.edits.first)
        #expect(counted.count == 1)
        #expect(counted.edit.crop == .little && counted.edit.style == "warm" && !counted.edit.kept && !counted.edit.series)
    }

    @Test func sendsOnceAWeekAndTriesOnceADay() async throws {
        let clock = Clock(), postbox = Postbox()
        let darkroom = try Darkroom(folder: prepared(decided: 0), library: FakeLibrary([]), eyes: FakeEyes(), now: { clock.now })
        func send() async throws { try await darkroom.sendStatistics(from: .mac, app: "1.2") { await postbox.take($0) } }
        try await darkroom.allowStatistics(true)
        try await darkroom.show("new")
        try await darkroom.decide("new", keep: ["a"])

        clock.now += 6 * 86_400
        try await send()
        #expect(await postbox.reports.isEmpty)

        clock.now += 86_400
        await postbox.set(isOpen: false)
        try await send()
        try await send()
        #expect(await postbox.reports.count == 1)
        #expect(await darkroom.statistics.edits.count == 1, "it stays until it is received")

        clock.now += 86_400
        await postbox.set(isOpen: true)
        try await send()
        let report = try #require(await postbox.reports.last)
        #expect(report.platform == .mac && report.app == "1.2" && report.edits.map(\.count) == [1])
        #expect(await darkroom.statistics.edits.isEmpty)

        clock.now += 30 * 86_400
        try await send()
        #expect(await postbox.reports.count == 2)
    }

    @Test func sendsRightAwayWhenAskedButNeverWithoutAYes() async throws {
        let postbox = Postbox()
        let darkroom = try Darkroom(folder: prepared(decided: 0), library: FakeLibrary([]), eyes: FakeEyes(), now: { noon })
        func send() async throws { try await darkroom.sendStatistics(from: .mac, app: "1.2", rightAway: true) { await postbox.take($0) } }
        try await send()
        try await darkroom.allowStatistics(true)
        try await send()
        #expect(await postbox.reports.isEmpty, "nothing is sent without a yes, or when nothing is waiting")

        try await darkroom.show("new")
        try await darkroom.decide("new", keep: ["a"])
        await postbox.set(isOpen: false)
        try await send()
        #expect(await darkroom.statistics.edits.count == 1, "it stays until it is received")
        await postbox.set(isOpen: true)
        try await send()
        #expect(await postbox.reports.map { $0.edits.map(\.count) } == [[1], [1]])
        #expect(await darkroom.statistics.edits.isEmpty)
    }

    @MainActor @Test func theQuestionComesWhenThePhotoIsGone() async throws {
        let darkroom = try Darkroom(folder: prepared(decided: Proposals.statisticsAskAfter - 1), library: FakeLibrary([]), eyes: FakeEyes(), now: { noon })
        let suite = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for other in Setting.allCases where other != .statistics { other.settle(in: defaults) }
        let model = DarkroomModel(darkroom: darkroom, defaults: defaults, access: { .authorized })
        await model.refresh()
        let new = try #require(model.suggestions.first { $0.id == "new" })
        await model.open(new)
        await model.judge(keep: false)
        let opened = try #require(model.suggestions.first { $0.id == "new" })
        #expect(model.screen == .done(opened))
        await model.close()
        #expect(model.screen == .question(.statistics) && model.questionCount == 1)
        await model.answer(.statistics, true)
        #expect(model.questions.isEmpty)
        #expect(model.statistics.choice == true)
    }

    /// A darkroom with ten answers behind it, seen by someone who has closed the last find.
    @MainActor private func asked(in defaults: UserDefaults, people: Bool = true) async throws -> DarkroomModel {
        let folder = try prepared(decided: Proposals.statisticsAskAfter)
        let darkroom = try Darkroom(
            folder: folder, library: FakeLibrary([]), eyes: FakeEyes(), now: { noon },
            people: people ? AddressBook(folder: folder.appending(path: "people"), recogniser: FakeRecogniser()) : nil
        )
        let model = DarkroomModel(darkroom: darkroom, defaults: defaults, access: { .authorized })
        await model.close()
        return model
    }

    @MainActor @Test func heAsksOnceAboutEachSettingWithoutAnAnswer() async throws {
        let suite = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        Setting.login.settle(in: defaults)   // only a Mac asks about this one, and only a phone about the next
        Setting.mobileData.settle(in: defaults)
        let model = try await asked(in: defaults)
        #expect(model.questions == [.original, .people, .moment])
        await model.answer(.original, false)
        #expect(model.screen == .question(.people) && model.questionCount == 3)
        await model.answer(.original, true)
        #expect(model.questions == [.people, .moment] && model.saving == .copy, "a second tap on the one before doesn't count")
        await model.answer(.people, false)
        #expect(model.people?.all.isOn == false)
        await model.answer(.moment, true)
        #expect(model.questions.isEmpty && model.freedom == .steady && model.statistics.choice == nil)

        #expect(try await asked(in: defaults).questions.isEmpty, "the rest wait for another day")
        Setting.setAsked(.distantPast, in: defaults)
        #expect(try await asked(in: defaults).questions == [.statistics])
    }

    @MainActor @Test func whatWasChosenUnderMoreIsNotAskedAbout() async throws {
        let suite = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        Setting.login.settle(in: defaults)
        let model = DarkroomModel(darkroom: nil, defaults: defaults, access: { .authorized })
        model.choose(Saving.copy)
        model.choose(Freedom.classic)
        model.require(wiFi: true)
        #expect(try await asked(in: defaults, people: false).questions == [.statistics])
    }
}

struct PictureTests {
    @Test func survivesTheTripToAnImageAndBack() throws {
        let picture = testPicture()
        #expect(try Picture(picture.image()).rgba == picture.rgba)
    }

    @Test func aCopyKeepsTheDateAndPlaceAndStandsUpright() throws {
        // A photo lying on its side, as cameras store them, with the details of the shot.
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try testPicture().image(), [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:07:14 12:00:00"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 57.72, kCGImagePropertyGPSLatitudeRef: "N"],
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))

        let upright = try Picture(file: data as Data)
        #expect(upright.width == 300 && upright.height == 400)
        let copy = try upright.file(detailsFrom: data as Data, quality: 0.9)
        #expect(try Picture(file: copy).width == 300)

        let source = try #require(CGImageSourceCreateWithData(copy as CFData, nil))
        let details = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let exif = details[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let gps = details[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "2026:07:14 12:00:00")
        #expect(abs((gps?[kCGImagePropertyGPSLatitude] as? Double ?? 0) - 57.72) < 0.001)
    }

    @Test func alikePicturesLookAlike() throws {
        let a = try #require(differenceHash(of: testPicture().image()))
        let smaller = try #require(differenceHash(of: testPicture(width: 200, height: 150).image()))
        #expect((a ^ smaller).nonzeroBitCount <= 10)
    }
}

private final class ThisBundle {}

@Suite(.timeLimit(.minutes(3)))
struct LivePhotoTests {
    /// The video is black for a second and then white, and doesn't say when the photo was taken.
    @Test func readsTheFramesOfAVideo() async throws {
        let file = try #require(Bundle(for: ThisBundle.self).url(forResource: "video", withExtension: "mp4"))
        func isLight(_ image: CGImage) throws -> Bool { try Picture(image).rgba[0] > 128 }
        let frames = try await videoFrames(in: file, longestSide: 160, perSecond: 12, reach: 1.5)
        #expect((20...24).contains(frames.count), "\(frames.count)")
        for frame in frames {
            #expect(frame.image.width == 160)
            #expect(try isLight(frame.image) == (frame.seconds >= 1), "\(frame.seconds)")
        }
        let whole = try await videoFrame(in: file, at: 1.5)
        #expect(whole.width == 320 && whole.height == 240)
    }
}

@Suite(.timeLimit(.minutes(3)))
struct VisionTests {
    @Test func whatStandsInFrontIsTheSubject() {
        let car = Box(x: 0.1, y: 0.1, width: 0.6, height: 0.4), wall = Box(x: 0, y: 0, width: 0.9, height: 0.9)
        let dog = Box(x: 0.6, y: 0.6, width: 0.1, height: 0.2), other = Box(x: 0.8, y: 0.5, width: 0.1, height: 0.2)
        let salient = VisionEyes.subject(animals: [], foreground: [], salient: [car, dog, wall])
        #expect(salient.subject == car)
        #expect(salient.clutter == [dog])
        let both = VisionEyes.subject(animals: [dog], foreground: [other], salient: [car, wall])
        #expect(both.subject.map { abs($0.x - 0.6) + abs($0.y - 0.5) + abs($0.width - 0.3) + abs($0.height - 0.3) < 1e-9 } == true)
        #expect(both.clutter == [car])
        let nearlyTheDog = Box(x: 0.58, y: 0.58, width: 0.13, height: 0.23)
        #expect(VisionEyes.subject(animals: [dog], foreground: [], salient: [nearlyTheDog, car]).clutter == [car], "the dog isn't clutter too")
        let close = VisionEyes.subject(animals: [], foreground: [wall], salient: [wall])
        #expect(close.subject == nil)
        #expect(close.clutter == [wall])
    }

    @Test func someoneSmallIsFoundInACorner() {
        let near = Box(x: 0.1, y: 0.1, width: 0.3, height: 0.8)
        var found = [near]
        let corner = VisionEyes.corners[3]   // the bottom right
        #expect(corner.x > 0.3 && corner.y > 0.3)
        let small = Box(x: 0.6, y: 0.3, width: 0.15, height: 0.3)
        let cut = Box(x: 0, y: 0.3, width: 0.1, height: 0.3), atTheEdge = Box(x: 0.9, y: 0.3, width: 0.1, height: 0.3)
        VisionEyes.add([small, cut, atTheEdge], from: corner, to: &found)
        #expect(found.count == 3)
        #expect(abs(found[1].x - (1.0 / 3 + 0.4)) < 1e-9 && abs(found[1].height - 0.2) < 1e-9)
        VisionEyes.add([small], from: corner, to: &found)
        #expect(found.count == 3)
    }

    @Test func someoneAtTheEdgeOfThePhotoIsTold() {
        #expect(!VisionEyes.isAtTheEdge(Box(x: 0.01, y: 0.01, width: 0.98, height: 0.98)))
        #expect(VisionEyes.isAtTheEdge(Box(x: 0, y: 0.4, width: 0.1, height: 0.2)))
        #expect(VisionEyes.isAtTheEdge(Box(x: 0.4, y: 0, width: 0.1, height: 0.2)))
        #expect(VisionEyes.isAtTheEdge(Box(x: 0.9, y: 0.4, width: 0.1, height: 0.2)))
        #expect(VisionEyes.isAtTheEdge(Box(x: 0.4, y: 0.8, width: 0.1, height: 0.2)))
    }

    /// The crop may leave out someone the edge already cuts, but only a person is a reason to crop.
    @Test func aSliverAtTheEdgeIsNoReasonToCrop() {
        let sliver = Box(x: 0.94, y: 0.4, width: 0.06, height: 0.2), subject = Box(x: 0.2, y: 0.125, width: 0.55, height: 0.75)
        let asPerson = SceneFacts(width: 4000, height: 3000, subject: subject, people: [subject, sliver])
        let asClutter = SceneFacts(width: 4000, height: 3000, subject: subject, people: [subject], clutter: [sliver])
        #expect(Cropper.choose(asPerson) != nil)
        #expect(Cropper.choose(asClutter) == nil)
    }

    @Test func someoneCutOffByAPartOfThePhotoIsNotAdded() {
        #expect(VisionEyes.tiles.count == 9)
        let middle = VisionEyes.tiles[4]
        #expect(middle == Box(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        let left = Box(x: 0, y: 0.4, width: 0.2, height: 0.2), right = Box(x: 0.8, y: 0.4, width: 0.2, height: 0.2)
        let above = Box(x: 0.4, y: 0, width: 0.2, height: 0.2), below = Box(x: 0.4, y: 0.8, width: 0.2, height: 0.2)
        var found: [Box] = []
        VisionEyes.add([left, right, above, below, Box(x: 0.4, y: 0.4, width: 0.2, height: 0.2)], from: middle, to: &found)
        #expect(found.count == 1)
        // At the edge of the photo itself they are as whole as they get.
        VisionEyes.add([left], from: VisionEyes.tiles[3], to: &found)
        VisionEyes.add([right], from: VisionEyes.tiles[5], to: &found)
        #expect(found.count == 3)
    }

    @Test func aSteepHorizonNeedsPostsThatLeanToo() {
        #expect(VisionEyes.trusted(horizon: -4.9, upright: nil, hasFaces: false) == -4.9)
        #expect(VisionEyes.trusted(horizon: 6.6, upright: nil, hasFaces: false) == nil)
        #expect(VisionEyes.trusted(horizon: 6.6, upright: 6, hasFaces: false) == 6.6)
    }

    @Test func aHorizonAloneTurnsPeopleOnlyALittle() {
        #expect(VisionEyes.trusted(horizon: 3.3, upright: nil, hasFaces: true) == 3.3)
        #expect(VisionEyes.trusted(horizon: -1.3, upright: nil, hasFaces: true) == -1.3)
        #expect(VisionEyes.trusted(horizon: -4, upright: nil, hasFaces: true) == nil)
        #expect(VisionEyes.trusted(horizon: 4, upright: nil, hasFaces: true) == nil)
        #expect(VisionEyes.trusted(horizon: 4, upright: 4, hasFaces: true) == 4)
    }

    @Test func twoAnimalsSideBySideAreMeantToBeLevel() throws {
        let left = Box(x: 0.1, y: 0.2, width: 0.3, height: 0.5), right = Box(x: 0.5, y: 0.24, width: 0.3, height: 0.5)
        let lean = try #require(VisionEyes.pair([right, left], animals: [left, right], shape: 4.0 / 3))
        #expect(abs(lean - 4.29) < 0.01)
        #expect(VisionEyes.pair([left, right], animals: [left], shape: 4.0 / 3) == nil, "the other is a car")
        #expect(VisionEyes.pair([left], animals: [left, right], shape: 4.0 / 3) == nil)
        let small = Box(x: 0.5, y: 0.45, width: 0.2, height: 0.25)
        #expect(VisionEyes.pair([left, small], animals: [left, small], shape: 4.0 / 3) == nil)
        let sitting = Box(x: 0.5, y: 0.14, width: 0.3, height: 0.56)
        #expect(VisionEyes.pair([left, sitting], animals: [left, sitting], shape: 4.0 / 3) == nil, "level, but one is taller")
        let far = Box(x: 0.5, y: 0.34, width: 0.3, height: 0.5)
        #expect(VisionEyes.pair([left, far], animals: [left, far], shape: 4.0 / 3) == nil)
    }

    @Test func theFileTellsHowFarDownTheCameraPointed() throws {
        func file(_ pull: [Double]?) throws -> Data {
            let data = NSMutableData()
            let destination = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
            let notes = pull.map { [kCGImagePropertyMakerAppleDictionary: ["8": $0]] as CFDictionary }
            CGImageDestinationAddImage(destination, try testPicture(width: 80, height: 60).image(), notes)
            #expect(CGImageDestinationFinalize(destination))
            return data as Data
        }
        #expect(abs(try #require(Picture.degreesDown(in: file([0.5, 0, -0.866]))) - 60) < 0.1)
        #expect(abs(try #require(Picture.degreesDown(in: file([0, -1, 0])))) < 0.1)
        #expect(try Picture.degreesDown(in: file([0, -0.2, -0.3])) == nil)
        #expect(try Picture.degreesDown(in: file(nil)) == nil)
    }

    /// Light and dark posts with soft edges that lean clockwise by 6 degrees.
    @Test func postsThatLeanAreSeen() async throws {
        let width = 600, height = 800, turn = 6 * Double.pi / 180
        var pixels: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                let across = Double(x - width / 2) * cos(turn) + Double(y - height / 2) * sin(turn)
                let level = UInt8(135 + 75 * min(max(sin(across / 80 * .pi) * 27, -1), 1))
                pixels += [level, level, level, 255]
            }
        }
        let scene = try await VisionEyes().scene(in: Picture(width: width, height: height, rgba: pixels).image())
        let upright = try #require(scene.upright)
        #expect(abs(upright - 6) < 0.5)
    }

    @Test func aMaskHasABoxAroundWhatIsLit() throws {
        for format in [kCVPixelFormatType_OneComponent8, kCVPixelFormatType_OneComponent32Float] {
            var made: CVPixelBuffer?
            CVPixelBufferCreate(nil, 50, 20, format, nil, &made)
            let mask = try #require(made)
            CVPixelBufferLockBaseAddress(mask, [])
            let start = try #require(CVPixelBufferGetBaseAddress(mask)), rowBytes = CVPixelBufferGetBytesPerRow(mask)
            for y in 0..<20 {
                for x in 0..<50 {
                    let isLit = (10..<30).contains(x) && (5..<10).contains(y)
                    if format == kCVPixelFormatType_OneComponent8 {
                        start.storeBytes(of: isLit ? 1 : 0, toByteOffset: y * rowBytes + x, as: UInt8.self)
                    } else {
                        start.storeBytes(of: isLit ? 1 : 0, toByteOffset: y * rowBytes + x * 4, as: Float.self)
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(mask, [])
            #expect(VisionEyes.box(around: mask) == Box(x: 0.2, y: 0.25, width: 0.4, height: 0.25))
        }
    }

    /// Light sky over a dark sea that leans clockwise by 4 degrees.
    @Test func aLeaningHorizonIsReadTheRightWay() async throws {
        let width = 1_200, height = 900, slope = tan(4 * Double.pi / 180)
        var pixels: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                let isSea = Double(y) > 450 + (Double(x) - 600) * slope
                pixels += isSea ? [20, 50, 80, 255] : [190, 210, 235, 255]
            }
        }
        let scene = try await VisionEyes().scene(in: Picture(width: width, height: height, rgba: pixels).image())
        let horizon = try #require(scene.horizon, "Vision found no horizon")
        #expect(abs(horizon - 4) < 1, "\(horizon)")
        #expect(scene.faces.isEmpty)
    }

    /// Sky over a chequered floor that goes away from the camera.
    @Test func theFloorAtOurFeetIsNearerThanTheSky() async throws {
        let width = 800, height = 600
        var pixels: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                let below = Double(y - 250)
                if below <= 0 { pixels += [150, 190, 235, 255]; continue }
                let away = 60 / below, across = Double(x - 400) / below
                let isLight = (Int((away * 8).rounded(.down)) + Int((across * 2).rounded(.down))) % 2 == 0
                pixels += isLight ? [200, 190, 170, 255] : [90, 70, 60, 255]
            }
        }
        let depth = try #require(await VisionEyes().depth(in: Picture(width: width, height: height, rgba: pixels).image()), "the model didn't answer")
        #expect(depth.width == 518 && depth.height == 392)
        let feet = depth.at(0.5, 0.95), middle = depth.at(0.5, 0.6), sky = depth.at(0.5, 0.1)
        #expect(feet > middle + 0.1 && middle > sky, "\(feet), \(middle), \(sky)")
    }

    @Test func visionKnowsTheNamesOfBigThings() {
        let known = Set(ClassifyImageRequest().supportedIdentifiers)
        #expect(BigThings.metres.keys.filter { !known.contains($0) }.sorted() == [])
        #expect(BigThings.metres([("vehicle", 0.9), ("motorcycle", 0.8), ("wheel", 0.7)]) == 2.1)
        #expect(BigThings.metres([("vehicle_toy", 0.6), ("car", 0.8)]) == nil)
        #expect(BigThings.metres([("rabbit", 0.9), ("horse", 0.1)]) == nil)
    }

    @Test func aHerdIsLongerThanEachOfTheCows() {
        let cow = Box(x: 0.1, y: 0.4, width: 0.2, height: 0.2), herd = Box(x: 0.1, y: 0.4, width: 0.8, height: 0.2)
        #expect(abs(BigThings.metres(across: herd, largest: cow, metres: 2.4, shape: 4.0 / 3) - 9.6) < 1e-9)
        #expect(abs(BigThings.metres(across: cow, largest: cow, metres: nil, shape: 4.0 / 3) - 0.4) < 1e-9)
    }
}

struct LooseCopiesTests {
    @Test func areRememberedAfterARestart() {
        let key = UUID().uuidString
        defer { UserDefaults.standard.removeObject(forKey: key) }
        #expect(LooseCopies(key: key).ids.isEmpty)
        LooseCopies(key: key).ids.insert("a")
        LooseCopies(key: key).ids.insert("b")
        #expect(LooseCopies(key: key).ids == ["a", "b"])
    }
}

/// Against the machine's own library, where CI has said yes to photos.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PHOTOS_ALLOWED"] == "1"), .timeLimit(.minutes(3)))
struct ApplePhotosTests {
    @Test func readsAPhotoAndSavesACopyNextToIt() async throws {
        // Its own second each time, so that a photo from an earlier run in the same library isn't taken for this one.
        let taken = Date(timeIntervalSince1970: Double(Int.random(in: 1_500_000_000..<1_700_000_000)))
        let file = try testPicture(width: 1_600, height: 1_200).file(quality: 0.9)
        nonisolated(unsafe) var created: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: file, options: nil)
            request.creationDate = taken
            request.location = CLLocation(latitude: 57.72, longitude: 10.58)
            request.isFavorite = true
            request.rating = .four
            request.caption = "The lighthouse"
            request.addKeyword("Skagen")
            if #available(iOS 27.3, macOS 27.3, *) { request.timeZone = TimeZone(identifier: "Asia/Tokyo") }
            created = request.placeholderForCreatedAsset?.localIdentifier
            let album = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "Holiday")
            album.addAssets([request.placeholderForCreatedAsset!] as NSArray)
        }
        let id = try #require(created)

        let library = ApplePhotos()
        let photo = try #require(await library.photos().first { $0.id == id })
        #expect(photo.taken == taken)
        #expect(abs((photo.latitude ?? 0) - 57.72) < 0.001)
        #expect(max(try await library.picture(of: id, longestSide: 512, mayDownload: false).width, 0) >= 512)

        let stable = try #require(await library.stableIDs(for: [id])[id])
        #expect(await library.ids(forStable: [stable])[stable] == id)

        let developed = try testPicture(width: 1_200, height: 900, seed: 30).file(quality: 0.9)
        let copyID = try await library.save(developed, nextTo: id, recipe: Recipe(balance: .none, style: .none), mayDownload: true)
        let copies = PHAsset.fetchAssets(with: .image, options: nil)
        let sameDate = copies.objects(at: IndexSet(integersIn: 0..<copies.count)).filter { $0.creationDate == taken }
        #expect(sameDate.count == 2)
        #expect(sameDate.allSatisfy { $0.location != nil })

        let copy = try #require(sameDate.first { $0.localIdentifier != id })
        #expect(copy.localIdentifier == copyID)
        // Not by counting: a new simulator adds Apple's own photos while the test runs.
        let seen = Set(await library.photos().map(\.id))
        #expect(seen.contains(id) && !seen.contains(copy.localIdentifier), "the app's own copies are left out")
        #expect(copy.isFavorite && copy.rating == .four)
        #expect(copy.extendedMetadata.caption == "The lighthouse")
        #expect(copy.extendedMetadata.keywords == ["Skagen"])
        if #available(iOS 27.3, macOS 27.3, *) { #expect(copy.extendedMetadata.timeZone?.identifier == "Asia/Tokyo") }
        let albums = PHAssetCollection.fetchAssetCollectionsContaining(copy, with: .album, options: nil)
        #expect(Set(albums.objects(at: IndexSet(integersIn: 0..<albums.count)).map(\.localizedTitle)) == ["Holiday", ApplePhotos.albumName])

        #expect(copy.pixelWidth == 1_200 && copy.pixelHeight == 900, "Photos shows the developed picture")
        #expect(try Picture(file: await library.original(of: copy.localIdentifier, mayDownload: false)).width == 1_200)
        let resources = PHAssetResource.assetResources(for: copy)
        let inside = try #require(resources.first { $0.type == .photo })
        let untouched = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try await PHAssetResourceManager.default().writeData(for: inside, toFile: untouched, options: nil)
        #expect(try Data(contentsOf: untouched) == file, "the original is inside, byte for byte")

        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: copy).revertAssetContentToOriginal() }
        let reverted = try #require(PHAsset.fetchAssets(withLocalIdentifiers: [copy.localIdentifier], options: nil).firstObject)
        #expect(reverted.pixelWidth == 1_600, "and can be brought back")
    }

    @Test func aCopySavedBeforeTheAppCouldSeeTheLibraryIsItsOwn() async throws {
        let file = try testPicture(seed: 7).file(quality: 0.9)
        nonisolated(unsafe) var created: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: file, options: nil)
            created = request.placeholderForCreatedAsset?.localIdentifier
        }
        let id = try #require(created)
        let library = ApplePhotos(looseCopies: LooseCopies(key: UUID().uuidString))
        #expect(await library.photos().contains { $0.id == id })

        library.looseCopies.ids = [id]
        #expect(await !library.photos().contains { $0.id == id })
        #expect(library.looseCopies.ids.isEmpty, "it is in the album now")
        #expect(await !library.photos().contains { $0.id == id })
    }
}

/// A face in every photo that is taken for the person its photo is named after, such as "ida-3".
private struct FakeRecogniser: Recogniser {
    let looked = Counter()
    func animals(in image: CGImage) -> (animals: [SeenAnimal], people: [Box]) { ([], []) }
    func faces(in image: CGImage, photo: String, folder: URL) -> [SeenFace] {
        looked.photos.withLock { _ = $0.insert(photo) }
        looked.inOrder.withLock { $0.append(photo) }
        return [SeenFace(id: photo, box: Box(x: 0.4, y: 0.2, width: 0.2, height: 0.3))]
    }
    func groups(in folder: URL) -> [String: String] {
        looked.photos.withLock { Dictionary(uniqueKeysWithValues: $0.map { ($0, String($0.prefix { $0 != "-" })) }) }
    }
    func forget(photos: [String], in folder: URL) { looked.photos.withLock { $0.subtract(photos) } }
    func close() {}
}

private final class Counter: Sendable {
    let photos = Mutex<Set<String>>([])
    let inOrder = Mutex<[String]>([])
}

/// How many times the find came after the questions.
@MainActor private final class Shown { var count = 0 }

@Suite(.serialized, .timeLimit(.minutes(3)))
@MainActor
struct PeopleTests {
    private let recogniser = FakeRecogniser()

    private func darkroom(_ photos: [LibraryPhoto]) throws -> Darkroom {
        let folder = tempFolder()
        return try Darkroom(
            folder: folder, library: FakeLibrary(photos), eyes: FakeEyes(), seed: 1, now: { noon },
            people: AddressBook(folder: folder.appending(path: "people"), recogniser: recogniser)
        )
    }

    private func model(_ darkroom: Darkroom) throws -> PeopleModel { try #require(PeopleModel(darkroom: darkroom, now: { noon })) }

    @Test func nobodyIsLookedForBeforeAYesAndEverythingIsGoneAfterANo() async throws {
        let darkroom = try darkroom(library()), people = try model(darkroom)
        await darkroom.work()
        await people.askOnTheWay()
        #expect(recogniser.looked.photos.withLock { $0.isEmpty })
        #expect(!people.isAsking && !people.all.isOn)

        await people.turnOn()
        await darkroom.work()
        await people.refresh()
        #expect(people.all.sightings.count == 26)
        people.show(.forget(nil))
        await people.forget()
        #expect(people.all == Acquaintances() && people.page == .list)
        await darkroom.work()
        #expect(await darkroom.people?.people == Acquaintances())
    }

    @Test func aNameIsAskedForAndTold() async throws {
        let darkroom = try darkroom(library()), people = try model(darkroom)
        await people.turnOn()
        await darkroom.work()
        await people.askOnTheWay()
        #expect(people.isAsking)
        guard case .who(let home) = people.page else { Issue.record("\(people.page)"); return }
        #expect(home.group == "home" && home.faces.count == 12)
        await people.name("  ")
        #expect(people.page == .who(home))
        await people.name(" Ida ")
        #expect(people.known.map(\.name) == ["Ida"])
        #expect(await people.goOn())
        guard case .who(let second) = people.page else { Issue.record("\(people.page)"); return }
        #expect((home.number, home.count) == (1, 2) && (second.number, second.count) == (2, 2) && second.group == "trip")
        #expect(!people.back() && !people.isAsking)
        // Once a day, unless the user goes to the list.
        await people.askOnTheWay()
        #expect(!people.isAsking)
        people.show(.list)
        people.ask()
        guard case .who(let trip) = people.page else { Issue.record("\(people.page)"); return }
        await people.name("Bo")
        await people.undoMeeting()
        #expect(people.page == .who(trip) && people.known.count == 1)
        await people.name("Bo")
        let found = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        #expect(await darkroom.found(found).title.contains("Bo"))
        #expect(await !darkroom.found(found, inNotification: true).title.contains("Bo"))
        #expect(await Set(darkroom.dates(of: found).keys) == Set(found.photos.map(\.photo)))
        let face = try #require(trip.faces.first)
        #expect(await darkroom.portrait(of: face).map { $0.width == $0.height } == true)
    }

    @Test func heDoesNotAskOnTopOfThePages() async throws {
        let darkroom = try darkroom(library()), people = try model(darkroom)
        await people.turnOn()
        await darkroom.work()
        await people.open()
        people.show(.forget(nil))
        await people.askOnTheWay()
        #expect(people.page == .forget(nil) && !people.isAsking)
        people.close()
        await people.askOnTheWay()
        #expect(people.isAsking)
    }

    @Test func heAsksWhoIsInAPhotoBeforeItIsShown() async throws {
        let darkroom = try darkroom(library()), people = try model(darkroom)
        await people.turnOn()
        await darkroom.work()
        await people.refresh()
        // Until someone has a name, the finds just come.
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        #expect(await !people.ask(before: trip) {})
        await people.open()
        people.ask()
        await people.name("Ida")
        #expect(people.close() == nil)

        let shown = Shown()
        #expect(await people.ask(before: trip) { shown.count += 1 })
        #expect(people.isAsking && shown.count == 0)
        guard case .who(let who) = people.page else { Issue.record("\(people.page)"); return }
        #expect(who.group == "trip" && who.count == 1 && who.hint == .last)
        await people.name("Bo")
        #expect(await !people.goOn())
        await people.close()?.value
        #expect(shown.count == 1 && !people.isAsking)
        #expect(await !people.ask(before: trip) {}, "asked is enough")
    }

    @Test func closingTheQuestionShowsThePhotoAnyway() async throws {
        let darkroom = try darkroom(library()), people = try model(darkroom)
        await people.turnOn()
        await darkroom.work()
        await people.refresh()
        people.ask()
        await people.name("Ida")
        people.close()
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        let shown = Shown()
        #expect(await people.ask(before: trip) { shown.count += 1 })
        await people.close()?.value
        #expect(shown.count == 1)
        #expect(await darkroom.toAskBefore(trip).groups.isEmpty)
    }

    @Test func thoseThatAreWaitingAreLookedAtFirstAndThenTheNewest() async throws {
        let photos = library(), darkroom = try darkroom(photos)
        await darkroom.work()
        let waiting = Set(await darkroom.suggestions.filter { $0.state == .waiting }.flatMap(\.photos).map { String($0.photo.dropFirst("cloud:".count)) })
        try #require(!waiting.isEmpty)
        try await darkroom.people?.turnOn()
        await darkroom.work()
        let order = recogniser.looked.inOrder.withLock { $0 }
        #expect(order.count == photos.count)
        #expect(Set(order.prefix(waiting.count)) == waiting)
        let taken = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0.taken) })
        let rest = order.dropFirst(waiting.count).compactMap { taken[$0] }
        #expect(rest == rest.sorted(by: >))
    }

    @Test func aWrongNameIsCorrectedOnThePhotoAndCanBeUndone() async throws {
        let darkroom = try darkroom(library()), people = try model(darkroom)
        await people.turnOn()
        await darkroom.work()
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip }), photo = trip.photos[0].photo
        let nobody = try #require(await people.here(photo))
        #expect(people.named(in: nobody).isEmpty, "nobody has a name")
        await people.refresh()
        people.ask()
        while case .who(let who) = people.page, who.group != "trip" { await people.notNow() }
        await people.name("Ida")
        people.close()

        let here = try #require(await people.here(photo)), one = try #require(people.named(in: here).first)
        #expect(one.someone.name == "Ida" && !one.isCorrected)
        await people.correct(one)
        let corrected = try #require(people.named(in: here).first)
        #expect(corrected.isCorrected && people.all.who(one.sighting) == nil)
        await people.correct(corrected)
        #expect(people.named(in: here).first == one)
        await people.correct(one)
        people.leavePhoto()
        #expect(people.named(in: here).isEmpty)
        #expect(await darkroom.people?.people.who(one.sighting) == nil, "it is remembered")
    }

    @Test func oneMoreRoundKnowsWhoIsInThePhotoBeforeItIsShown() async throws {
        let darkroom = try darkroom(library()), people = try model(darkroom)
        await people.turnOn()
        guard case .found(let id) = await darkroom.oneMoreRound() else { Issue.record("found nothing"); return }
        let find = try #require(await darkroom.suggestions.first { $0.id == id })
        await people.refresh()
        for photo in find.photos {
            let here = try #require(await people.here(photo.photo))
            #expect(people.all.sightings.first { $0.photo == here }?.group != nil)
        }
        #expect(people.all.sightings.count == find.photos.count, "the others can wait")
    }

    @Test func someoneNewIsNamedRightOnThePhoto() async throws {
        let darkroom = try darkroom(library()), people = try model(darkroom)
        await people.turnOn()
        await darkroom.work()
        let trip = try #require(await darkroom.suggestions.first { $0.kind == .trip })
        let here = try #require(await people.here(trip.photos[0].photo)), one = try #require(people.strangers(in: here).first)
        people.ask(about: one)
        guard case .who(let who) = people.page else { Issue.record("\(people.page)"); return }
        #expect(people.isAsking && who.faces.first == one.sighting)
        await people.notNow()
        #expect(!people.isAsking && people.strangers(in: here) == [one], "it can still be tapped")
        people.close()
        people.ask(about: one)
        await people.name("Ida")
        #expect(await !people.goOn() && !people.isAsking)
        #expect(people.strangers(in: here).isEmpty && people.named(in: here).map(\.someone.name) == ["Ida"])
    }

    @Test func twoGroupsCanBeTheSameOne() async throws {
        let darkroom = try darkroom(library()), people = try model(darkroom)
        await people.turnOn()
        await darkroom.work()
        await people.open()
        people.ask()
        await people.name("Ida")
        #expect(people.back())
        people.ask()
        let ida = try #require(people.known.first)
        guard case .who(let who) = people.page else { Issue.record("\(people.page)"); return }
        people.show(.whichOne(who))
        await people.join(ida.id)
        #expect(people.page == .met(who, id: ida.id, isNew: false))
        #expect(people.photos(people.faces(of: ida.id)) == 26)
        await people.undoMeeting()
        #expect(people.photos(people.faces(of: ida.id)) == 20)
    }

    @Test func someoneHiddenIsLeftOutOfWhatIsWaiting() async throws {
        let darkroom = try darkroom(library()), people = try model(darkroom)
        await people.turnOn()
        await darkroom.work()
        await people.open()
        people.ask()
        await people.name("Ida")
        let ida = try #require(people.known.first)
        await people.hide(ida.id, true)
        func shown() async -> [String] { await darkroom.suggestions.flatMap(\.photos).map(\.photo) }
        #expect(await shown().allSatisfy { !$0.contains("home") })
        await darkroom.work()
        #expect(await shown().allSatisfy { !$0.contains("home") })
        await people.hide(ida.id, false)
        await darkroom.work()
        #expect(await shown().contains { $0.contains("home") })
    }
}
