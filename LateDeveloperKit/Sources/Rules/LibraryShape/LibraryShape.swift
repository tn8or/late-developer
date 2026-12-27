/// The shape of a photo library in rough steps, and exactly what a tester can send us. Only in test builds, and it goes away
/// before the App Store (LATE-84).
///
/// Every number is counted by itself. Nothing says which trip was both long and far away, because a few such facts together
/// could point to one person. With only one or two trips those numbers would still belong together, so then they are left out. There are no dates, months, seasons or places, and nothing to tell one sender from another.
/// The Worker in tools/library-shape refuses anything that isn't listed here.
public struct LibraryShape: Codable, Equatable, Sendable {
    /// One answer for the whole library.
    public enum Fact: String, CaseIterable, Codable, Sendable {
        case photos, years, usualPlaces, moved, withoutPlace, placeFromNeighbour, lookedAt, nearDoubles, usualMoments
        case todayTripsAYear, proposedTripsAYear, seconds
    }

    /// How many there are in each step. Steps with none are left out.
    public enum Count: String, CaseIterable, Codable, Sendable {
        case daysByDistance, busyStretches
        case todayTripDays, todayTripPhotos, todayTripMoments, todayTripDistance, todayTripGap, todayTripWithoutPlace
        case todayEventPhotos, todayEventMoments
        case proposedTripDays, proposedTripPhotos, proposedTripMoments, proposedTripDistance, proposedTripGap, proposedTripWithoutPlace
        case proposedEventDays, proposedEventPhotos, proposedEventMoments
    }

    public struct Step: Codable, Equatable, Sendable {
        /// Such as "50-100" kilometres.
        public var step: String
        /// How many, in rough steps too.
        public var count: String
    }

    public var version = 1
    public var platform: Report.Platform
    /// The app's version, such as "1.2".
    public var app: String
    public var facts: [String: String]
    public var counts: [String: [Step]]

    public subscript(fact: Fact) -> String { facts[fact.rawValue] ?? "" }
    public subscript(count: Count) -> [Step] { counts[count.rawValue] ?? [] }

    /// - Parameter clock: Seconds from any starting point, to see how long the finding takes.
    public init(_ photos: [PhotoFacts], platform: Report.Platform, app: String, clock: () -> Double) {
        self.platform = platform
        self.app = app

        let began = clock()
        var proposed = ProposedFinder(photos)
        let took = clock() - began

        let photographs = photos.filter(\.isPhotograph).sorted(by: PhotoFacts.byTime)
        let withoutPlace = Set(photographs.lazy.filter { $0.place == nil }.map(\.id))
        let given = proposed.photos.count { withoutPlace.contains($0.id) && $0.place != nil }
        let first = photographs.first?.taken, last = photographs.last?.taken
        let years = first.flatMap { first in last.map { Double($0.seconds - first.seconds) / 86_400 / 365.25 } } ?? 0
        // So long after the last photo that no series is held back for being new.
        let later = Moment(seconds: (last?.seconds ?? 0) + 60 * day)
        let today = SeriesFinder.find(photos.map { photo in
            var free = photo
            free.isUnavailable = false
            free.wasInSeries = false
            return free
        }, now: later)
        let todayTrips = today.filter { $0.kind == .trip }.map(\.photos)

        /// From the nearest usual place.
        func distance(_ photo: PhotoFacts) -> Double? {
            guard let place = photo.place else { return nil }
            return proposed.usualPlaces(around: photo.taken).map { kilometres(place, $0) }.min()
        }

        var mostUsual: [ProposedFinder.Place] = []
        var daily: [Int64: Double] = [:]
        for photo in proposed.photos {
            if let top = proposed.usualPlaces(around: photo.taken).first {
                if mostUsual.last.map({ kilometres($0, top) > ProposedFinder.awayKilometres }) ?? true { mostUsual.append(top) }
            }
            if let distance = distance(photo) { daily[photo.taken.day] = max(daily[photo.taken.day] ?? 0, distance) }
        }

        let looks = photographs.filter { $0.look != nil }
        let doubles = zip(looks, looks.dropFirst()).count { $1.isNearDuplicate(of: $0) }
        let usualMoments = proposed.stretches.map(\.moments).sorted()
        func aYear(_ trips: [[PhotoFacts]]) -> String { Steps.tripsAYear.name(Double(trips.count) / max(years, 1)) }

        let facts: [Fact: String] = [
            .photos: Steps.library.name(photographs.count),
            .years: Steps.years.name(years),
            .usualPlaces: Steps.few.name(last.map { proposed.usualPlaces(around: $0).count } ?? 0),
            .moved: mostUsual.count > 1 ? "yes" : "no",
            .withoutPlace: Steps.share(withoutPlace.count, of: photographs.count),
            .placeFromNeighbour: Steps.share(given, of: withoutPlace.count),
            .lookedAt: Steps.share(looks.count, of: photographs.count),
            .nearDoubles: Steps.share(doubles, of: looks.count),
            .usualMoments: Steps.few.name(usualMoments.isEmpty ? 0 : usualMoments[usualMoments.count / 2]),
            .todayTripsAYear: aYear(todayTrips),
            .proposedTripsAYear: aYear(proposed.trips),
            .seconds: Steps.seconds.name(took),
        ]

        func days(_ photos: [PhotoFacts]) -> Double { Double(photos.last!.taken.day - photos[0].taken.day + 1) }
        func size(_ photos: [PhotoFacts]) -> Double { Double(photos.count) }
        func moments(_ photos: [PhotoFacts]) -> Double { Double(ProposedFinder.moments(photos)) }
        func farthest(_ photos: [PhotoFacts]) -> Double { photos.compactMap(distance).max() ?? 0 }
        func gap(_ photos: [PhotoFacts]) -> Double {
            Double(zip(photos, photos.dropFirst()).map { $1.taken.seconds - $0.taken.seconds }.max() ?? 0) / 3_600
        }
        func placeless(_ photos: [PhotoFacts]) -> Double { Double(photos.count { withoutPlace.contains($0.id) }) / Double(photos.count) * 100 }

        let todayEvents = today.filter { $0.kind == .event }.map(\.photos)
        let counts: [Count: [Double]] = [
            .daysByDistance: Array(daily.values),
            .busyStretches: proposed.stretches.map { Double($0.moments) / Double($0.usualMoments) }.filter { $0 >= 2 },
            .todayTripDays: todayTrips.map(days),
            .todayTripPhotos: todayTrips.map(size),
            .todayTripMoments: todayTrips.map(moments),
            .todayTripDistance: todayTrips.map(farthest),
            .todayTripGap: todayTrips.map(gap),
            .todayTripWithoutPlace: todayTrips.map(placeless),
            .todayEventPhotos: todayEvents.map(size),
            .todayEventMoments: todayEvents.map(moments),
            .proposedTripDays: proposed.trips.map(days),
            .proposedTripPhotos: proposed.trips.map(size),
            .proposedTripMoments: proposed.trips.map(moments),
            .proposedTripDistance: proposed.trips.map(farthest),
            .proposedTripGap: proposed.trips.map(gap),
            .proposedTripWithoutPlace: proposed.trips.map(placeless),
            .proposedEventDays: proposed.events.map(days),
            .proposedEventPhotos: proposed.events.map(size),
            .proposedEventMoments: proposed.events.map(moments),
        ]
        self.facts = Dictionary(uniqueKeysWithValues: facts.map { ($0.rawValue, $1) })
        let found = ["todayTrip": todayTrips, "todayEvent": todayEvents, "proposedTrip": proposed.trips, "proposedEvent": proposed.events]
        let tooFew = found.filter { $0.value.count < 3 }.keys
        self.counts = Dictionary(uniqueKeysWithValues: counts.map { count, values in
            (count.rawValue, tooFew.contains { count.rawValue.hasPrefix($0) } ? [] : count.steps.counting(values))
        })
    }
}

extension LibraryShape.Fact {
    /// Every answer it can have.
    var answers: [String] {
        switch self {
        case .photos: Steps.library.names
        case .years: Steps.years.names
        case .usualPlaces, .usualMoments: Steps.few.names
        case .moved: ["yes", "no"]
        case .withoutPlace, .placeFromNeighbour, .lookedAt, .nearDoubles: Steps.percent.names + ["none"]
        case .todayTripsAYear, .proposedTripsAYear: Steps.tripsAYear.names
        case .seconds: Steps.seconds.names
        }
    }
}

extension LibraryShape.Count {
    var steps: Steps {
        switch self {
        case .daysByDistance, .todayTripDistance, .proposedTripDistance: .kilometres
        case .busyStretches: .timesUsual
        case .todayTripDays, .proposedTripDays, .proposedEventDays: .days
        case .todayTripPhotos, .todayEventPhotos, .proposedTripPhotos, .proposedEventPhotos: .series
        case .todayTripMoments, .todayEventMoments, .proposedTripMoments, .proposedEventMoments: .moments
        case .todayTripGap, .proposedTripGap: .hours
        case .todayTripWithoutPlace, .proposedTripWithoutPlace: .percent
        }
    }
}

/// Where one rough step ends and the next begins. A value on a limit belongs to the step above it.
struct Steps {
    /// Where each step starts, and its name.
    var steps: [(from: Double, name: String)]
    var names: [String] { steps.map(\.name) }

    func name(_ value: Double) -> String { (steps.last { $0.from <= value } ?? steps[0]).name }
    func name(_ value: Int) -> String { name(Double(value)) }

    /// The steps that hold any, in order.
    func counting(_ values: some Sequence<Double>) -> [LibraryShape.Step] {
        let names = values.map(name)
        return steps.compactMap { step in
            let count = names.count { $0 == step.name }
            return count == 0 ? nil : LibraryShape.Step(step: step.name, count: Self.amount.name(count))
        }
    }

    static func share(_ part: Int, of whole: Int) -> String {
        whole == 0 ? "none" : percent.name(Double(part) / Double(whole) * 100)
    }

    static let amount = Steps(steps: [
        (1, "1"), (2, "2"), (3, "3-5"), (6, "6-10"), (11, "11-20"), (21, "21-50"), (51, "51-100"), (101, "101-300"), (301, "301-1000"), (1001, "1001+"),
    ])
    static let library = Steps(steps: [
        (0, "0-300"), (301, "301-1000"), (1001, "1001-3000"), (3001, "3001-10000"), (10001, "10001-30000"), (30001, "30001+"),
    ])
    static let years = Steps(steps: [(0, "0-1"), (1, "1-3"), (3, "3-6"), (6, "6-11"), (11, "11+")])
    static let few = Steps(steps: [(0, "0"), (1, "1"), (2, "2"), (3, "3"), (4, "4+")])
    static let percent = Steps(steps: [(0, "0-5"), (5, "5-20"), (20, "20-50"), (50, "50-80"), (80, "80-100")])
    static let tripsAYear = Steps(steps: [(0, "0-3"), (3, "3-7"), (7, "7-16"), (16, "16-41"), (41, "41+")])
    static let seconds = Steps(steps: [(0, "0-1"), (1, "1-5"), (5, "5-20"), (20, "20-60"), (60, "60+")])
    static let kilometres = Steps(steps: [(0, "0-25"), (25, "25-50"), (50, "50-100"), (100, "100-300"), (300, "300+")])
    static let timesUsual = Steps(steps: [(2, "2-3"), (3, "3-5"), (5, "5+")])
    static let days = Steps(steps: [(1, "1"), (2, "2-3"), (4, "4-7"), (8, "8-14"), (15, "15-30"), (31, "31+")])
    static let series = Steps(steps: [(3, "3-7"), (8, "8-20"), (21, "21-50"), (51, "51-150"), (151, "151-400"), (401, "401+")])
    static let moments = Steps(steps: [(1, "1-3"), (4, "4-7"), (8, "8-15"), (16, "16-30"), (31, "31-60"), (61, "61+")])
    static let hours = Steps(steps: [(0, "0-12"), (12, "12-36"), (36, "36-72"), (72, "72+")])
}
