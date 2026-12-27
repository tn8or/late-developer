/// The new rules for finding trips and busy days, as in LATE-90, here only to be measured next to today's.
/// Without the camera models, which can't be seen without opening every photo, so any photo can lend its place to one without. Goes away with the measuring (LATE-84).
struct ProposedFinder {
    typealias Place = (latitude: Double, longitude: Double)

    static let awayKilometres = 50.0
    /// A trip goes on after this long without photos, and longer if the next one is taken near the last.
    static let gapHours: Int64 = 24
    static let quietDays: Int64 = 3
    static let quietKilometres = 25.0
    static let halfYear: Int64 = 182 * day
    static let eventMinMoments = 4
    static let eventTimesUsual = 3.0
    /// For the hours before and after, such as the preparations the day before.
    static let aroundMinMoments = 3
    static let aroundTimesUsual = 2.0
    static let momentSeconds: Int64 = 600

    /// Photos taken close together in time and place, and what is usual around then.
    struct Stretch {
        var photos: [PhotoFacts]
        var moments = 0
        var usualMoments = 1
    }

    /// The photographs by time. One without a place has the one of the photo nearest in time, within a day.
    let photos: [PhotoFacts]
    private(set) var trips: [[PhotoFacts]] = []
    private(set) var events: [[PhotoFacts]] = []
    /// What is left when the trips are taken out.
    private(set) var stretches: [Stretch] = []
    private let library: [PhotoFacts]
    private let wholeLibrary: [(place: Place, months: Int, days: Int)]
    /// By fortnight.
    private var usual: [Int64: [Place]] = [:]

    init(_ all: [PhotoFacts]) {
        library = all.filter(\.isPhotograph).sorted(by: PhotoFacts.byTime)
        wholeLibrary = Self.byMonths(library[...])
        photos = Self.withPlaces(library)
        trips = findTrips()
        let away = Set(trips.joined().map(\.id))
        stretches = Self.stretches(photos.filter { !away.contains($0.id) })
        events = findEvents()
    }

    /// The usual places around a time, the most usual first.
    mutating func usualPlaces(around time: Moment) -> [Place] {
        let fortnight = time.day / 14
        if let known = usual[fortnight] { return known }
        // Places with photos from at least a third as many different months as the place with most, half a year to each side,
        // and a tenth as many days. Without the days, a few short visits would hide real trips nearby.
        let places = Self.byMonths(library.around(time.seconds, within: Self.halfYear, at: \.taken.seconds))
        // Too little to go by around that time, so the whole library decides.
        let known = (places.first?.months ?? 0) >= 3 ? places : wholeLibrary
        let result = known.first.map { top in
            [top.place] + known.dropFirst().filter { $0.months >= 3 && $0.months * 3 >= top.months && $0.days * 10 >= top.days }.map(\.place)
        } ?? []
        usual[fortnight] = result
        return result
    }

    static func moments(_ sorted: [PhotoFacts]) -> Int {
        var count = 0
        var began = Int64.min / 2
        for photo in sorted where photo.taken.seconds - began > momentSeconds {
            count += 1
            began = photo.taken.seconds
        }
        return count
    }

    private static func withPlaces(_ sorted: [PhotoFacts]) -> [PhotoFacts] {
        func nearest(_ indices: some Sequence<Int>) -> [Int: Int] {
            var result: [Int: Int] = [:]
            var last: Int?
            for index in indices {
                if sorted[index].place != nil { last = index } else { result[index] = last }
            }
            return result
        }
        let before = nearest(sorted.indices), after = nearest(sorted.indices.reversed())
        var result = sorted
        for index in sorted.indices where sorted[index].place == nil {
            func distance(_ other: Int) -> Int64 { abs(sorted[other].taken.seconds - sorted[index].taken.seconds) }
            guard let near = [before[index], after[index]].compactMap({ $0 }).min(by: { distance($0) < distance($1) }), distance(near) <= day
            else { continue }
            result[index].latitude = sorted[near].latitude
            result[index].longitude = sorted[near].longitude
        }
        return result
    }

    /// Tenth-of-a-degree squares, the one with photos from most different months first.
    private static func byMonths(_ photos: ArraySlice<PhotoFacts>) -> [(place: Place, months: Int, days: Int)] {
        struct Square: Hashable { var latitude: Int, longitude: Int }
        struct Tally { var latitude = 0.0, longitude = 0.0, count = 0.0, months: Set<Int> = [], days: Set<Int64> = [], first: Int64 }
        var tallies: [Square: Tally] = [:]
        for photo in photos {
            guard let place = photo.place else { continue }
            let square = Square(latitude: Int((place.latitude * 10).rounded(.down)), longitude: Int((place.longitude * 10).rounded(.down)))
            var tally = tallies.removeValue(forKey: square) ?? Tally(first: photo.taken.seconds)
            tally.latitude += place.latitude
            tally.longitude += place.longitude
            tally.count += 1
            if tally.days.insert(photo.taken.day).inserted { tally.months.insert(photo.taken.date.year * 12 + photo.taken.date.month) }
            tallies[square] = tally
        }
        return tallies.values
            .sorted { ($0.months.count, $0.days.count, -$0.first) > ($1.months.count, $1.days.count, -$1.first) }
            .map { ((latitude: $0.latitude / $0.count, longitude: $0.longitude / $0.count), $0.months.count, $0.days.count) }
    }

    private mutating func findTrips() -> [[PhotoFacts]] {
        var trips: [[PhotoFacts]] = []
        var isOpen = false
        for photo in photos {
            guard let here = photo.place else { continue }
            if usualPlaces(around: photo.taken).contains(where: { kilometres(here, $0) <= Self.awayKilometres }) {
                isOpen = false
            } else if isOpen, Self.goesOn(from: trips.last!.last!, to: photo) {
                trips[trips.count - 1].append(photo)
            } else {
                trips.append([photo])
                isOpen = true
            }
        }
        return trips.filter { $0.count >= Proposals.seriesMin }
    }

    private static func goesOn(from last: PhotoFacts, to photo: PhotoFacts) -> Bool {
        let gap = photo.taken.seconds - last.taken.seconds
        if gap <= gapHours * hour { return true }
        return gap <= quietDays * day && kilometres(last.place!, photo.place!) <= quietKilometres
    }

    private static func stretches(_ sorted: [PhotoFacts]) -> [Stretch] {
        var groups: [[PhotoFacts]] = []
        for photo in sorted {
            if let last = groups.last, photo.taken.seconds - last.last!.taken.seconds <= Int64(Proposals.eventGapHours) * hour, isNear(photo, last) {
                groups[groups.count - 1].append(photo)
            } else {
                groups.append([photo])
            }
        }
        var stretches = groups.map { Stretch(photos: $0, moments: moments($0)) }
        for index in stretches.indices {
            let near = stretches.around(stretches[index].photos[0].taken.seconds, within: halfYear, at: \.photos[0].taken.seconds).map(\.moments).sorted()
            stretches[index].usualMoments = near[near.count / 2]
        }
        return stretches
    }

    /// Stretches with clearly more moments than usual. Forty shots of one cat are one moment.
    private func findEvents() -> [[PhotoFacts]] {
        func isBusy(_ stretch: Stretch, atLeast: Int, times: Double) -> Bool {
            Double(stretch.moments) >= max(Double(atLeast), times * Double(stretch.usualMoments))
        }
        var events: [[PhotoFacts]] = []
        var taken = Set<Int>()
        for index in stretches.indices where !taken.contains(index) && stretches[index].photos.count >= Proposals.eventMinPhotos
            && isBusy(stretches[index], atLeast: Self.eventMinMoments, times: Self.eventTimesUsual) {
            // Busy hours up to a day before and after in the same place are the same event, also with a quiet moment in between.
            var first = index, last = index
            func joins(_ other: Int) -> Bool {
                !taken.contains(other) && isBusy(stretches[other], atLeast: Self.aroundMinMoments, times: Self.aroundTimesUsual)
                    && Self.isNear(stretches[other].photos[0], stretches[index].photos)
            }
            var other = index - 1
            while other >= 0, stretches[first].photos[0].taken.seconds - stretches[other].photos.last!.taken.seconds <= day {
                if joins(other) { first = other }
                other -= 1
            }
            other = index + 1
            while other < stretches.count, stretches[other].photos[0].taken.seconds - stretches[last].photos.last!.taken.seconds <= day {
                if joins(other) { last = other }
                other += 1
            }
            let together = (first...last).filter { !taken.contains($0) && Self.isNear(stretches[$0].photos[0], stretches[index].photos) }
            taken.formUnion(together)
            events.append(together.flatMap { stretches[$0].photos })
        }
        return events
    }

    private static func isNear(_ photo: PhotoFacts, _ group: [PhotoFacts]) -> Bool {
        guard let here = photo.place, let start = group.lazy.compactMap(\.place).first else { return true }
        return kilometres(here, start) <= Proposals.eventKilometres
    }
}

private extension Array {
    /// Those within some time of `time`, in an array that is sorted by it.
    func around(_ time: Int64, within: Int64, at key: (Element) -> Int64) -> ArraySlice<Element> {
        func firstIndex(from limit: Int64) -> Int {
            var low = 0, high = count
            while low < high {
                let middle = (low + high) / 2
                if key(self[middle]) < limit { low = middle + 1 } else { high = middle }
            }
            return low
        }
        return self[firstIndex(from: time - within)..<firstIndex(from: time + within + 1)]
    }
}
