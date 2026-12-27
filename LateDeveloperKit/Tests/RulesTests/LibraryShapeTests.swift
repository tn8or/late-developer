import Foundation
import Testing
@testable import Rules

/// Goes away with the measuring (LATE-84).
struct LibraryShapeTests {
    /// The Worker is tested with the example, and refuses anything that isn't in the list of answers.
    private static let folder = Shared.directory.deletingLastPathComponent().appendingPathComponent("tools/library-shape")
    private let home = (55.0, 10.0), summerHouse = (56.0, 10.0), farAway = (39.0, 1.4)

    /// `count` photos, `every` seconds apart, from an hour on a day.
    private func shots(_ day: Int64, hour: Int64 = 12, count: Int = 1, every: Int64 = 1_200, at place: (Double, Double)?) -> [PhotoFacts] {
        (0..<count).map { i in
            let seconds = (18_000 + day) * 86_400 + hour * 3_600 + Int64(i) * every
            return PhotoFacts(id: "\(seconds)", taken: Moment(seconds: seconds), latitude: place?.0, longitude: place?.1)
        }
    }

    /// Four years: something from home every third day, a week away each summer, a few weekends and two parties a year.
    private var library: [PhotoFacts] {
        var photos: [PhotoFacts] = []
        for year in Int64(0)..<4 {
            let start = year * 365
            let away = (start + 190..<start + 197), weekends = [start + 60, start + 120, start + 280]
            for day in stride(from: start, to: start + 365, by: 3) where !away.contains(day) && !weekends.contains(day) {
                photos += shots(day, count: 2, every: 30, at: home)
            }
            for day in away { photos += shots(day, hour: 9, count: 12, at: day % 7 == 3 ? nil : farAway) }
            for day in weekends { photos += shots(day, hour: 9, count: 5, at: summerHouse) }
            for day in [start + 100, start + 300] { photos += shots(day, hour: 15, count: 14, at: home) }
        }
        return photos
    }

    private func shape(_ photos: [PhotoFacts]) -> LibraryShape { LibraryShape(photos, platform: .iphone, app: "0.1", clock: { 0 }) }

    @Test func sendsExactlyThis() throws {
        let answers = [
            "facts": Dictionary(uniqueKeysWithValues: LibraryShape.Fact.allCases.map { ($0.rawValue, $0.answers) }),
            "counts": Dictionary(uniqueKeysWithValues: LibraryShape.Count.allCases.map { ($0.rawValue, $0.steps.names) }),
            "amounts": ["all": Steps.amount.names],
        ]
        try check(shape(library), "example.json")
        try check(answers, "answers.json")
    }

    /// Set WRITE_EXAMPLE to write the files again after a change.
    private func check(_ value: some Encodable, _ name: String) throws {
        let file = Self.folder.appendingPathComponent(name)
        if ProcessInfo.processInfo.environment["WRITE_EXAMPLE"] != nil {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(value).write(to: file)
        }
        #expect(try JSON(encoding: value) == JSONDecoder().decode(JSON.self, from: Data(contentsOf: file)), "\(name)")
    }

    @Test func everyAnswerIsThereAndHasAKnownStep() {
        for shape in [shape(library), shape([]), shape(shots(0, at: nil))] {
            #expect(Set(shape.facts.keys) == Set(LibraryShape.Fact.allCases.map(\.rawValue)))
            #expect(Set(shape.counts.keys) == Set(LibraryShape.Count.allCases.map(\.rawValue)))
            for fact in LibraryShape.Fact.allCases { #expect(fact.answers.contains(shape[fact]), "\(fact)") }
        }
    }

    /// The same library in another place, at another time of year, gives the same report.
    @Test func neitherPlacesNorDatesCanBeSeen() {
        let moved = library.map { photo in
            var moved = photo
            moved.taken.seconds += 500 * 86_400
            moved.longitude = photo.longitude.map { $0 + 40 }
            return moved
        }
        #expect(shape(moved) == shape(library))
    }

    @Test func oneOrTwoTripsAreNotDescribed() {
        let photos = library.filter { $0.taken.day < 18_000 + 80 }   // one weekend away
        #expect(ProposedFinder(photos).trips.count == 1)
        #expect(shape(photos)[.proposedTripDays].isEmpty)
        #expect(shape(photos)[.todayTripDistance].isEmpty)
        #expect(!shape(library)[.proposedTripDays].isEmpty)
    }

    @Test func seesThatSomeoneMoved() {
        let before = stride(from: Int64(0), to: 700, by: 4).flatMap { shots($0, at: home) }
        let after = stride(from: Int64(700), to: 1_400, by: 4).flatMap { shots($0, at: (57, 12)) }
        #expect(shape(before)[.moved] == "no")
        #expect(shape(before + after)[.moved] == "yes")
        #expect(shape(before + after)[.usualPlaces] == "1")
    }

    @Test func aFewShortVisitsDoNotMakeAPlaceUsual() {
        let everyday = (Int64(0)..<150).flatMap { shots($0, at: home) }
        let visits = [Int64(10), 40, 70, 100, 130].flatMap { shots($0, hour: 14, at: summerHouse) }
        #expect(shape(everyday + visits)[.usualPlaces] == "1")
        let often = (Int64(0)..<150).filter { $0 % 7 == 0 }.flatMap { shots($0, hour: 14, at: summerHouse) }
        #expect(shape(everyday + often)[.usualPlaces] == "2")
    }

    @Test func countsNearDoublesOnlyAmongThoseLookedAt() {
        var photos = shots(0, count: 40, every: 60, at: home)
        for index in 0..<20 { photos[index].look = index % 2 == 0 ? UInt64(index) << 40 | 0xFFFF_0000 : photos[index - 1].look! }
        #expect(shape(photos)[.lookedAt] == "50-80")
        #expect(shape(shots(0, count: 40, at: home))[.nearDoubles] == "none")
    }

    @Test func limitsBelongToTheStepAbove() {
        #expect(Steps.kilometres.name(49.9) == "25-50")
        #expect(Steps.kilometres.name(50) == "50-100")
        #expect(Steps.library.name(300) == "0-300")
        #expect(Steps.library.name(301) == "301-1000")
        #expect(Steps.share(1, of: 20) == "5-20")
        #expect(Steps.share(0, of: 0) == "none")
        #expect(Steps.days.counting([1, 2, 3, 3, 40]) == [.init(step: "1", count: "1"), .init(step: "2-3", count: "3-5"), .init(step: "31+", count: "1")])
    }
}
