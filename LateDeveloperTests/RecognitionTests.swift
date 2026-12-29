import CoreGraphics
import Foundation
import ImageIO
import Rules
import Synchronization
import Testing
@testable import LateDeveloper

private struct Fake: Recogniser {
    struct State {
        var animals: [SeenAnimal] = []
        var people: [Box] = []
        var faces: [SeenFace] = []
        var groups: [String: String] = [:]
        var forgotten: [String] = []
    }
    final class Store: Sendable { let state = Mutex(State()) }
    let store = Store()
    var whileFinding: @Sendable () async -> Void = {}

    func animals(in image: CGImage) async throws -> (animals: [SeenAnimal], people: [Box]) { store.state.withLock { ($0.animals, $0.people) } }
    func faces(in image: CGImage, photo: String, folder: URL) async throws -> [SeenFace] {
        await whileFinding()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("face".utf8).write(to: folder.appending(path: photo))
        return store.state.withLock { $0.faces }
    }
    func groups(in folder: URL) async throws -> [String: String] { store.state.withLock { $0.groups } }
    func forget(photos: [String], in folder: URL) async throws { store.state.withLock { $0.forgotten += photos } }
    func close() async {}

    func shows(animals: [SeenAnimal] = [], people: [Box] = [], faces: [SeenFace] = []) {
        store.state.withLock { ($0.animals, $0.people, $0.faces) = (animals, people, faces) }
    }
    func sorts(_ groups: [String: String]) { store.state.withLock { $0.groups = groups } }
}

private final class Later: Sendable { let book = Mutex<AddressBook?>(nil) }

private let place = Box(x: 0.1, y: 0.2, width: 0.3, height: 0.4)
private func animal(_ number: Int) -> SeenAnimal { SeenAnimal(box: place, look: (0..<8).map { $0 == number ? 1 : 0.01 }) }
private func tempFolder() -> URL { .temporaryDirectory.appending(path: UUID().uuidString) }
private let dot = CGContext(
    data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
)!.makeImage()!

struct AddressBookTests {
    @Test func nothingIsOpenedOrStoredBeforeAYes() async throws {
        let folder = tempFolder()
        let book = AddressBook(folder: folder, recogniser: Fake())
        #expect(try await !book.look(at: "a") { Issue.record("opened"); return dot })
        try await book.regroup()
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func theSameAnimalIsKnownAgainAfterARestart() async throws {
        let folder = tempFolder(), fake = Fake()
        fake.shows(animals: [animal(1), animal(2)])
        let first = AddressBook(folder: folder, recogniser: fake)
        try await first.turnOn()
        #expect(try await first.look(at: "a") { dot })
        try await first.regroup()

        let book = AddressBook(folder: folder, recogniser: fake)
        #expect(await book.hasSeen("a"))
        fake.shows(animals: [animal(1)])
        #expect(try await book.look(at: "b") { dot })
        let seen = await book.people.sightings
        #expect(seen.count == 3 && seen[0].group == seen[2].group && seen[0].group != seen[1].group)
        #expect(await book.place(of: seen[2].id)?.box == place)
        #expect(await book.place(of: seen[2].id)?.photo == "b")
    }

    @Test func aNameFollowsAPersonIntoANewGroup() async throws {
        let folder = tempFolder(), fake = Fake()
        let book = AddressBook(folder: folder, recogniser: fake)
        try await book.turnOn()
        for face in ["1", "2", "3"] {
            fake.shows(faces: [SeenFace(id: face, box: place)])
            try await book.look(at: "photo \(face)") { dot }
        }
        fake.sorts(["1": "old", "2": "old", "3": "alone"])
        try await book.regroup()
        try await book.change { $0.name(group: "old", "Ida", id: "ida") }
        fake.sorts(["1": "new", "2": "new", "3": "new"])
        try await book.regroup()
        let again = AddressBook(folder: folder, recogniser: fake)
        #expect(await again.people.who("3")?.name == "Ida")
    }

    @Test func aNoDeletesEverythingAlsoThePhotoBeingLookedAt() async throws {
        let folder = tempFolder()
        var fake = Fake()
        let later = Later()
        fake.whileFinding = { try? await later.book.withLock { $0 }?.turnOff() }
        fake.shows(animals: [animal(1)])
        let book = AddressBook(folder: folder, recogniser: fake)
        try await book.turnOn()
        try await book.look(at: "a") { dot }
        #expect(await book.people.sightings.count == 1)
        later.book.withLock { $0 = book }
        #expect(try await !book.look(at: "b") { dot })
        #expect(await book.people == Acquaintances())
        #expect(await !book.hasSeen("a"))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func aPhotoWhoseNamesWereNeverWrittenIsLookedAtAgain() async throws {
        let folder = tempFolder(), fake = Fake()
        fake.shows(animals: [animal(1)])
        let first = AddressBook(folder: folder, recogniser: fake)
        try await first.turnOn()
        try await first.look(at: "a") { dot }
        try await first.regroup()
        try await first.look(at: "b") { dot }
        let book = AddressBook(folder: folder, recogniser: fake)
        #expect(await book.hasSeen("a"))
        #expect(await !book.hasSeen("b"))
    }

    @Test func photosThatAreGoneAreForgotten() async throws {
        let folder = tempFolder(), fake = Fake()
        fake.shows(animals: [animal(1)])
        let first = AddressBook(folder: folder, recogniser: fake)
        try await first.turnOn()
        for photo in ["a", "b"] { try await first.look(at: photo) { dot } }
        try await first.keepOnly(["b"])
        #expect(fake.store.state.withLock { $0.forgotten } == ["a"])
        let book = AddressBook(folder: folder, recogniser: fake)
        #expect(await book.people.sightings.map(\.photo) == ["b"])
        #expect(await !book.hasSeen("a"))
    }

    @Test func aPhotoThatStoppedTheAppIsNotSearchedForFacesAgain() async throws {
        let folder = tempFolder(), stopped = tempFolder()
        var fake = Fake()
        // What is on disk if the app stops in the middle of looking for faces.
        fake.whileFinding = { try? FileManager.default.copyItem(at: folder, to: stopped) }
        fake.shows(animals: [animal(1)], faces: [SeenFace(id: "face", box: Box(x: 0.7, y: 0.7, width: 0.1, height: 0.1))])
        let first = AddressBook(folder: folder, recogniser: fake)
        try await first.turnOn()
        try await first.look(at: "a") { dot }
        #expect(await first.people.sightings.count == 2)

        fake.whileFinding = {}
        let book = AddressBook(folder: stopped, recogniser: fake)
        #expect(try await book.look(at: "a") { dot })
        #expect(await book.people.sightings.map(\.kind) == [.animal])
        #expect(try await book.look(at: "b") { dot })
        #expect(await book.people.sightings.filter { $0.photo == "b" }.count == 2)
    }

    /// iOS stops apps in the background all the time, and that says nothing about the tool.
    @Test func beingStoppedInTheBackgroundIsNotTheToolsFault() async throws {
        let folder = tempFolder(), stopped = tempFolder()
        var fake = Fake()
        let later = Later()
        fake.whileFinding = {
            await later.book.withLock { $0 }?.mayBeStopped(true)
            try? FileManager.default.copyItem(at: folder, to: stopped)
        }
        fake.shows(faces: [SeenFace(id: "face", box: place)])
        let first = AddressBook(folder: folder, recogniser: fake)
        later.book.withLock { $0 = first }
        try await first.turnOn()
        try await first.look(at: "a") { dot }
        fake.whileFinding = {}
        let book = AddressBook(folder: stopped, recogniser: fake)
        #expect(try await book.look(at: "a") { dot })
        #expect(await book.people.sightings.count == 1)
    }

    @Test func theToolIsLeftAloneAfterThreeStopsUntilANewVersion() async throws {
        var folder = tempFolder()
        var fake = Fake()
        fake.shows(faces: [SeenFace(id: "face", box: place)])
        try await AddressBook(folder: folder, recogniser: fake, version: "1").turnOn()
        for photo in ["a", "b", "c"] {
            let now = folder, stopped = tempFolder()
            fake.whileFinding = { try? FileManager.default.copyItem(at: now, to: stopped) }
            #expect(try await AddressBook(folder: now, recogniser: fake, version: "1").look(at: photo) { dot })
            folder = stopped
        }
        fake.whileFinding = {}
        let same = AddressBook(folder: folder, recogniser: fake, version: "1")
        #expect(try await !same.look(at: "d") { Issue.record("opened"); return dot })
        #expect(await !same.hasSeen("d"))
        let next = AddressBook(folder: folder, recogniser: fake, version: "2")
        #expect(try await next.look(at: "d") { dot })
        #expect(await next.people.sightings.count == 1)
    }

    @Test func aDogsFaceIsNotAPersons() {
        let face = Box(x: 0.4, y: 0.4, width: 0.1, height: 0.1), dog = Box(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
        #expect(AddressBook.isAnimals(face, animals: [dog], people: []))
        #expect(!AddressBook.isAnimals(face, animals: [dog], people: [Box(x: 0.2, y: 0.2, width: 0.6, height: 0.8)]))
        #expect(!AddressBook.isAnimals(face, animals: [], people: []))
    }
}

/// The real models, on a cat (CC0) and a portrait from NASA (public domain).
@Suite(.serialized, .timeLimit(.minutes(3)))
struct AppleRecogniserTests {
    private final class Here {}

    private func open(_ name: String, isMirrored: Bool = false) throws -> CGImage {
        let file = try #require(Bundle(for: Here.self).url(forResource: name, withExtension: "jpg"))
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        if !isMirrored { return image }
        var picture = try Picture(image)
        let old = picture.rgba, width = picture.width
        var new = old
        for i in 0..<width * picture.height {
            let from = i / width * width + width - 1 - i % width
            for channel in 0..<4 { new[i * 4 + channel] = old[from * 4 + channel] }
        }
        picture = Picture(width: width, height: picture.height, rgba: new)
        return try picture.image()
    }

    @Test func aCatIsKnownAlsoWhenMirrored() async throws {
        let recogniser = AppleRecogniser()
        let started = ContinuousClock.now
        let one = try await recogniser.animals(in: open("cat")).animals
        let other = try await recogniser.animals(in: open("cat", isMirrored: true)).animals
        let took = ContinuousClock.now - started
        try #require(one.count == 1 && other.count == 1)
        #expect(one[0].look.count == 384)
        let answer = Likeness.find(other[0].look, kind: .animal, groups: ["cat": [one[0].look]], owners: [:])
        #expect(answer == .group("cat"), "\(took)")
        #expect(try await recogniser.animals(in: open("portrait")).animals.isEmpty)
    }

    @Test func aPersonIsFoundAndSorted() async throws {
        let folder = tempFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let recogniser = AppleRecogniser()
        let old = folder.appending(path: "copy-old.jpg")
        try Data("old".utf8).write(to: old)
        #if targetEnvironment(simulator)
        // The tool stops the app here, so it must not be asked. The Mac tests the rest.
        await #expect(throws: RecogniserError.noTool) { try await recogniser.faces(in: open("portrait"), photo: "one", folder: folder) }
        #else
        let one = try await recogniser.faces(in: open("portrait"), photo: "one", folder: folder)
        let other = try await recogniser.faces(in: open("portrait", isMirrored: true), photo: "other", folder: folder)
        try #require(one.count == 1 && other.count == 1)
        // The eyes and the mouth are inside, counted from the top left.
        let box = one[0].box
        #expect(box.x < 0.4 && box.x + box.width > 0.49 && box.y < 0.2 && box.y + box.height > 0.27, "\(box)")
        let groups = try await recogniser.groups(in: folder)
        #expect(groups[one[0].id] != nil && groups[one[0].id] == groups[other[0].id], "\(groups)")
        try await recogniser.forget(photos: ["one"], in: folder)
        #expect(try await recogniser.groups(in: folder).keys.sorted() == [other[0].id])
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(!left.contains { $0.hasSuffix(".jpg") })
        #endif
    }
}
