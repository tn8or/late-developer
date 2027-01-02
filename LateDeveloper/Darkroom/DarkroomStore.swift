import Foundation
import Rules

/// What a quick look at a photo told us.
struct Surveyed: Codable, Equatable, Sendable {
    var id: String
    var score: Double?
    var look: UInt64?
    var isDocument: Bool
    /// Whether its video was searched for a sharper moment. Only done when the user allows it, see `Freedom`.
    var isSought: Bool?
    var sharper: SharperMoment?
    /// It would come out almost as it is, so a copy would be the same photo twice. Only known once it was developed.
    var isAlike: Bool?
}

/// The frame of a photo's own video that is better than the photo.
struct SharperMoment: Codable, Equatable, Sendable {
    /// Into the video.
    var seconds: Double
    var score: Double?
}

/// Everything the darkroom remembers, in small files that can be written while the phone is locked.
struct DarkroomStore {
    private struct Notes: Codable {
        var device = UUID().uuidString
        var weights: [String: Double] = [:]
        /// Photos of kept suggestions whose copies are saved already, so a stop halfway doesn't save them twice.
        var savedCopies: [String: [String]] = [:]
        /// Where those copies are in the library, by suggestion and photo. Older versions didn't note it.
        var copyIDs: [String: [String: String]]?
        /// Those that are an edit of the original instead of a copy, by suggestion.
        var edits: [String: Set<String>]?
        /// Those where the user knows that their own edit goes, by suggestion.
        var warned: [String: Set<String>]?
        /// Those that Photos was asking about, by suggestion. If the app was stopped there, the answer isn't known.
        var asking: [String: Set<String>]?
        var alike: Alike?
        /// Suggestions that the user asked for a photo of, or took back out of the bin. They are shown whatever they look like.
        var wanted: Set<String>?
    }

    /// How far apart Apple's descriptions of two pictures are when the pictures count as different. A new system may describe them in a new way.
    private struct Alike: Codable {
        var limit: Double
        var system: String
    }

    /// The anonymous statistics, and what is needed to count them right. Only `statistics` is ever sent.
    struct Tally: Codable, Equatable {
        var statistics = Statistics()
        /// When sending was last tried, in seconds since 1970.
        var triedAt: Int64?
    }

    /// Photos he couldn't get hold of, by local id, and when he tried.
    struct LeftAlone: Codable, Equatable {
        var inCloud: [String: Date] = [:]
        /// Those whose video can't be read or fetched.
        var videos: [String: Date] = [:]
        /// Those that couldn't be fetched from iCloud. They go last the next time.
        var notFetched: Set<String>?
        /// How many he has tried to fetch, and on which day.
        var fetches: Int?
        var day: Int64?
    }

    private(set) var surveyed: [String: Surveyed] = [:]
    private(set) var suggestions: [String: Suggestion] = [:]
    private(set) var tally = Tally()
    private(set) var leftAlone = LeftAlone()
    private var notes = Notes()
    private let folder: URL

    init(folder: URL) throws {
        self.folder = folder
        for name in ["suggestions", "previews"] {
            try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
        }
        try excludeFromBackup(folder.appending(path: "previews"))

        if let data = try? Data(contentsOf: notesFile), let stored = try? JSONDecoder().decode(Notes.self, from: data) {
            notes = stored
        } else {
            try write(JSONEncoder().encode(notes), to: notesFile)
        }
        if let data = try? Data(contentsOf: tallyFile), let stored = try? JSONDecoder().decode(Tally.self, from: data) { tally = stored }
        if let data = try? Data(contentsOf: leftAloneFile), let stored = try? JSONDecoder().decode(LeftAlone.self, from: data) { leftAlone = stored }
        // One line per photo. A line cut short by a sudden stop is skipped, and the photo looked at again.
        for line in ((try? Data(contentsOf: surveyFile)) ?? Data()).split(separator: UInt8(ascii: "\n")) {
            if let photo = try? JSONDecoder().decode(Surveyed.self, from: Data(line)) { surveyed[photo.id] = photo }
        }
        for file in try FileManager.default.contentsOfDirectory(at: folder.appending(path: "suggestions"), includingPropertiesForKeys: nil) {
            // Written by a newer version of the app, or damaged: leave it alone.
            guard let suggestion = try? Suggestion.decode(Data(contentsOf: file)) else { continue }
            suggestions[suggestion.id] = suggestion
        }
    }

    var device: String { notes.device }
    var taste: Taste { Taste(weights: notes.weights) }

    mutating func add(_ photos: [Surveyed]) throws {
        var lines = Data("\n".utf8)
        for photo in photos {
            surveyed[photo.id] = photo
            lines += try JSONEncoder().encode(photo) + Data("\n".utf8)
        }
        if !FileManager.default.fileExists(atPath: surveyFile.path) {
            try write(Data(), to: surveyFile)
            // Another phone has other ids for the same photos, so there it would be of no use.
            try excludeFromBackup(surveyFile)
        }
        let file = try FileHandle(forWritingTo: surveyFile)
        defer { try? file.close() }
        try file.seekToEnd()
        try file.write(contentsOf: lines)
    }

    mutating func save(_ suggestion: Suggestion) throws {
        try write(suggestion.encoded(), to: suggestionFile(suggestion.id))
        let dropped = Set((suggestions[suggestion.id]?.photos ?? []).filter { $0.recipe != nil }.map(\.photo))
            .subtracting(suggestion.photos.filter { $0.recipe != nil }.map(\.photo))
        suggestions[suggestion.id] = suggestion
        for photo in dropped { try? FileManager.default.removeItem(at: preview(photo, in: suggestion.id)) }
    }

    mutating func remove(_ suggestion: Suggestion) throws {
        try FileManager.default.removeItem(at: suggestionFile(suggestion.id))
        suggestions[suggestion.id] = nil
        for photo in suggestion.photos { try? FileManager.default.removeItem(at: preview(photo.photo, in: suggestion.id)) }
    }

    mutating func learn(_ taste: Taste) throws {
        notes.weights = taste.weights
        try saveNotes()
    }

    mutating func save(_ next: Tally) throws {
        guard next != tally else { return }
        try write(JSONEncoder().encode(next), to: tallyFile)
        tally = next
    }

    mutating func note(_ next: LeftAlone) throws {
        guard next != leftAlone else { return }
        try write(JSONEncoder().encode(next), to: leftAloneFile)
        try excludeFromBackup(leftAloneFile)   // like the survey
        leftAlone = next
    }

    var alikeLimit: Double? { notes.alike.flatMap { $0.system == Self.system ? $0.limit : nil } }

    mutating func setAlikeLimit(_ limit: Double) throws {
        notes.alike = Alike(limit: limit, system: Self.system)
        try saveNotes()
    }

    private static var system: String { ProcessInfo.processInfo.operatingSystemVersionString }

    func isCopySaved(_ photo: String, in suggestion: String) -> Bool { notes.savedCopies[suggestion]?.contains(photo) ?? false }

    func copyID(of photo: String, in suggestion: String) -> String? { notes.copyIDs?[suggestion]?[photo] }

    mutating func markCopySaved(_ photo: String, in suggestion: String, as id: String? = nil) throws {
        notes.savedCopies[suggestion, default: []].append(photo)
        if let id {
            var ids = notes.copyIDs ?? [:]
            ids[suggestion, default: [:]][photo] = id
            notes.copyIDs = ids
        }
        try saveNotes()
    }

    func isEdit(_ photo: String, in suggestion: String) -> Bool { notes.edits?[suggestion]?.contains(photo) ?? false }

    func isWarned(_ photo: String, in suggestion: String) -> Bool { notes.warned?[suggestion]?.contains(photo) ?? false }

    mutating func markWarned(_ photos: Set<String>, in suggestion: String) throws {
        var warned = notes.warned ?? [:]
        warned[suggestion, default: []].formUnion(photos)
        notes.warned = warned
        try saveNotes()
    }

    func isWanted(_ suggestion: String) -> Bool { notes.wanted?.contains(suggestion) ?? false }

    mutating func markWanted(_ suggestion: String) throws {
        notes.wanted = (notes.wanted ?? []).union([suggestion])
        try saveNotes()
    }

    var asking: [String: Set<String>] { notes.asking ?? [:] }

    /// An empty set once there is an answer.
    mutating func markAsking(_ photos: Set<String>, in suggestion: String) throws {
        if photos.isEmpty, notes.asking?[suggestion] == nil { return }
        var asking = notes.asking ?? [:]
        asking[suggestion] = photos.isEmpty ? nil : photos
        notes.asking = asking
        try saveNotes()
    }

    mutating func markEdited(_ photos: Set<String>, in suggestion: String) throws {
        notes.savedCopies[suggestion, default: []] += photos.sorted()
        var edits = notes.edits ?? [:]
        edits[suggestion, default: []].formUnion(photos)
        notes.edits = edits
        notes.asking?[suggestion] = nil
        try saveNotes()
    }

    mutating func markCopyRemoved(_ photo: String, in suggestion: String) throws {
        notes.savedCopies[suggestion]?.removeAll { $0 == photo }
        notes.copyIDs?[suggestion]?[photo] = nil
        notes.edits?[suggestion]?.remove(photo)
        try saveNotes()
    }

    func preview(_ photo: String, in suggestion: String) -> URL {
        folder.appending(path: "previews/\(suggestion)-\(String(fingerprint(photo), radix: 16)).heic")
    }

    func writePreview(_ data: Data, of photo: String, in suggestion: String) throws {
        try write(data, to: preview(photo, in: suggestion))
    }

    private var surveyFile: URL { folder.appending(path: "survey.jsonl") }
    private var leftAloneFile: URL { folder.appending(path: "left-alone.json") }
    private var notesFile: URL { folder.appending(path: "notes.json") }
    private var tallyFile: URL { folder.appending(path: "statistics.json") }
    private func suggestionFile(_ id: String) -> URL { folder.appending(path: "suggestions/\(id).json") }
    private func saveNotes() throws { try write(JSONEncoder().encode(notes), to: notesFile) }

    private func excludeFromBackup(_ file: URL) throws {
        var file = file, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
    }

    private func write(_ data: Data, to file: URL) throws {
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// FNV-1a: the same number for the same text every time the app runs, unlike Swift's own hash.
func fingerprint(_ text: String) -> UInt64 {
    text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
}
