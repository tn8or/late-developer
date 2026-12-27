import CoreGraphics
import Foundation
import Rules

/// A face, by the id that its tool gave it.
struct SeenFace: Equatable, Sendable {
    var id: String
    var box: Box
}

/// An animal, and the numbers a model gives for what it looks like.
struct SeenAnimal: Equatable, Sendable {
    var box: Box
    var look: [Float]
}

/// Tells faces and animals apart from others of their kind. Only `AddressBook` asks it.
protocol Recogniser: Sendable {
    /// Those that are large enough to tell apart, and the people that were found on the way.
    func animals(in image: CGImage) async throws -> (animals: [SeenAnimal], people: [Box])
    /// Finds the faces and remembers them in `folder`.
    func faces(in image: CGImage, photo: String, folder: URL) async throws -> [SeenFace]
    /// Which of the faces in `folder` are the same person. By face, the group it is in.
    func groups(in folder: URL) async throws -> [String: String]
    func forget(photos: [String], in folder: URL) async throws
    /// Lets go of everything in memory.
    func close() async
}

/// The people and animals in the photos, and what the user calls them. It stays on this device, and is left out of backups.
/// Until the user has said yes nothing is opened, looked at or stored.
actor AddressBook {
    /// A photo that has been looked at, also when nobody was in it.
    private struct Page: Codable {
        var photo: String
        var figures: [Figure]
    }

    private struct Figure: Codable {
        var id: String
        var box: [Double]
        /// Only for animals. Apple's tool keeps what it needs to know about faces.
        var look: Data?
    }

    private struct Book: Codable {
        var people = Acquaintances()
        /// The folder for Apple's tool. A new one after each yes, so nothing from before can end up in it.
        var faces = UUID().uuidString
    }

    private let folder: URL
    private let recogniser: any Recogniser
    private var book = Book()
    private var seen: [String: Page] = [:]
    private var looks: [String: [Float]] = [:]
    /// Goes up when everything is deleted, so a photo that was being looked at just then isn't added afterwards.
    private var volume = 0
    /// Photos with someone in them since the names were written. The whole file is written each time, so not for every photo.
    private var unsaved = 0
    private static let saveEvery = 25
    /// Photos that Apple's tool is looking for faces in. One that is here at the start stopped the app last time,
    /// or was cut off, and is never given to the tool again. Otherwise the same photo could stop the app every night.
    private var risky: Set<String> = []

    var people: Acquaintances { book.people }

    init(folder: URL, recogniser: any Recogniser) {
        self.folder = folder
        self.recogniser = recogniser
        guard let data = try? Data(contentsOf: Self.names(in: folder)), let stored = try? JSONDecoder().decode(Book.self, from: data),
              stored.people.isOn else {
            try? FileManager.default.removeItem(at: folder)
            return
        }
        book = stored
        risky = (try? JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: Self.risks(in: folder)))) ?? []
        // The names are written last. Without them a photo has to be looked at again.
        let known = Set(stored.people.sightings.map(\.id))
        for line in ((try? Data(contentsOf: Self.pages(in: folder))) ?? Data()).split(separator: UInt8(ascii: "\n")) {
            guard let page = try? JSONDecoder().decode(Page.self, from: Data(line)), page.figures.allSatisfy({ known.contains($0.id) }) else { continue }
            seen[page.photo] = page
            for figure in page.figures { looks[figure.id] = figure.look.map(Self.numbers) }
        }
    }

    // What the user says

    /// The user said yes.
    func turnOn() throws {
        guard !book.people.isOn else { return }
        var next = Book()
        next.people.turnOn()
        try write(next)
    }

    /// The user said no, or changed their mind. Every face and name is deleted at once.
    func turnOff() async throws {
        volume += 1
        book = Book()
        seen = [:]
        looks = [:]
        risky = []
        unsaved = 0
        try deleteFolder()
        let now = volume
        await recogniser.close()
        // It may have written something on its way out.
        if volume == now, !book.people.isOn { try deleteFolder() }
    }

    /// A name, "you know them already", "that's not them" and so on.
    func change(_ step: (inout Acquaintances) -> Void) throws {
        guard book.people.isOn else { return }
        var next = book
        step(&next.people)
        // Saying no takes `turnOff`, which also deletes the faces.
        guard next.people.isOn else { return }
        try write(next)
    }

    // What the app sees

    func hasSeen(_ photo: String) -> Bool { seen[photo] != nil }

    /// Finds out who is in a photo. False, without opening it, if the user hasn't said yes or it was looked at before.
    /// Follow a number of these with `regroup`.
    @discardableResult
    func look(at photo: String, open: @Sendable () async throws -> CGImage) async throws -> Bool {
        guard book.people.isOn, seen[photo] == nil else { return false }
        let before = volume, faceFolder = self.faceFolder
        // The user may say no at any of the stops.
        let image = try await open()
        guard volume == before else { return false }
        let found = try await recogniser.animals(in: image)
        guard volume == before else { return false }
        try FileManager.default.createDirectory(at: faceFolder, withIntermediateDirectories: true)
        var faces: [SeenFace] = []
        if !risky.contains(photo) {
            try write(risky: risky.union([photo]))
            do {
                faces = try await recogniser.faces(in: image, photo: photo, folder: faceFolder)
            } catch {
                if volume == before { try write(risky: risky.subtracting([photo])) } else { try? FileManager.default.removeItem(at: faceFolder) }
                throw error
            }
            if volume == before { try write(risky: risky.subtracting([photo])) }
        }
        guard volume == before else {
            try? FileManager.default.removeItem(at: faceFolder)
            if !book.people.isOn { try deleteFolder() }
            return false
        }
        guard seen[photo] == nil else { return false }

        var page = Page(photo: photo, figures: [])
        // A dog's face can look like a person's.
        for face in faces where !Self.isAnimals(face.box, animals: found.animals.map(\.box), people: found.people) {
            book.people.add(Sighting(id: face.id, photo: photo, kind: .person, group: nil))
            page.figures.append(Figure(id: face.id, box: Self.list(face.box)))
        }
        for animal in found.animals {
            let id = UUID().uuidString
            let group: String? = switch Likeness.find(animal.look, kind: .animal, groups: animalGroups, owners: owners) {
            case .group(let group): group
            case .new: UUID().uuidString
            case .unsure: nil
            }
            book.people.add(Sighting(id: id, photo: photo, kind: .animal, group: group))
            looks[id] = animal.look
            page.figures.append(Figure(id: id, box: Self.list(animal.box), look: animal.look.withUnsafeBytes { Data($0) }))
        }
        seen[photo] = page
        try append(page)
        if !page.figures.isEmpty {
            unsaved += 1
            if unsaved >= Self.saveEvery { try write(book) }
        }
        return true
    }

    /// Sorts the faces, now that there are more of them, and writes down what `look` found.
    func regroup() async throws {
        guard book.people.isOn, !seen.isEmpty else { return }
        let before = volume
        let groups = try await recogniser.groups(in: faceFolder)
        guard volume == before else { return }
        book.people.regroup(groups, kind: .person)
        try write(book)
    }

    /// Forgets the photos that are gone from the library.
    func keepOnly(_ photos: Set<String>) async throws {
        let gone = seen.keys.filter { !photos.contains($0) }
        guard book.people.isOn, !gone.isEmpty else { return }
        for photo in gone {
            for figure in seen[photo]?.figures ?? [] { looks[figure.id] = nil }
            seen[photo] = nil
            book.people.remove(photo: photo)
        }
        try write(risky: risky.intersection(photos))
        try write(Data(), to: Self.pages(in: folder))
        for page in seen.values { try append(page) }
        try write(book)
        try await recogniser.forget(photos: gone, in: faceFolder)
    }

    /// Where a face or an animal is, to show it when the app asks who it is.
    func place(of sighting: String) -> (photo: String, box: Box)? {
        guard let photo = book.people.sightings.first(where: { $0.id == sighting })?.photo,
              let box = seen[photo]?.figures.first(where: { $0.id == sighting })?.box, box.count == 4 else { return nil }
        return (photo, Box(x: box[0], y: box[1], width: box[2], height: box[3]))
    }

    private var animalGroups: [String: [[Float]]] {
        var groups: [String: [[Float]]] = [:]
        for sighting in book.people.sightings where sighting.kind == .animal {
            if let group = sighting.group, let look = looks[sighting.id] { groups[group, default: []].append(look) }
        }
        return groups
    }

    private var owners: [String: String] {
        book.people.known.reduce(into: [:]) { owners, someone in for group in someone.groups { owners[group] = someone.id } }
    }

    /// In an animal, and with no person around it.
    static func isAnimals(_ face: Box, animals: [Box], people: [Box]) -> Bool {
        func holds(_ whole: Box) -> Bool {
            let width = min(face.x + face.width, whole.x + whole.width) - max(face.x, whole.x)
            let height = min(face.y + face.height, whole.y + whole.height) - max(face.y, whole.y)
            return max(width, 0) * max(height, 0) > 0.8 * face.width * face.height
        }
        return animals.contains(where: holds) && !people.contains(where: holds)
    }

    // Files

    private static func names(in folder: URL) -> URL { folder.appending(path: "names.json") }
    private static func pages(in folder: URL) -> URL { folder.appending(path: "seen.jsonl") }
    private static func risks(in folder: URL) -> URL { folder.appending(path: "risky.json") }
    private var faceFolder: URL { folder.appending(path: "faces-\(book.faces)") }

    private func deleteFolder() throws {
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    private func write(_ next: Book) throws {
        try write(JSONEncoder().encode(next), to: Self.names(in: folder))
        book = next
        unsaved = 0
    }

    private func write(risky next: Set<String>) throws {
        try write(JSONEncoder().encode(next), to: Self.risks(in: folder))
        risky = next
    }

    private func append(_ page: Page) throws {
        let file = Self.pages(in: folder)
        if !FileManager.default.fileExists(atPath: file.path) { try write(Data(), to: file) }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        // A line cut short by a sudden stop must not spoil the next one.
        try handle.write(contentsOf: Data("\n".utf8) + JSONEncoder().encode(page) + Data("\n".utf8))
    }

    private func write(_ data: Data, to file: URL) throws {
        if !FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var folder = self.folder, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
        }
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private static func list(_ box: Box) -> [Double] { [box.x, box.y, box.width, box.height] }

    private static func numbers(_ data: Data) -> [Float] {
        var numbers = [Float](repeating: 0, count: data.count / MemoryLayout<Float>.stride)
        _ = numbers.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        return numbers
    }
}
